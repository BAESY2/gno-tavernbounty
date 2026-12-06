// Package tavernbounty implements a trustless on-chain bounty escrow,
// partial milestone settlement, arbiter dispute resolution, and verified
// contributor reputation registry for Gno.land (Gnome Tavern 2026).
package tavernbounty

import (
	"chain"
	"chain/banker"
	"chain/runtime"
	"chain/runtime/unsafe"
	"strconv"
	"strings"

	"gno.land/p/nt/avl/v0"
	"gno.land/p/nt/ufmt/v0"
)

const (
	StatusOpen      = "OPEN"
	StatusCompleted = "COMPLETED"
	StatusRefunded  = "REFUNDED"
	StatusCancelled = "CANCELLED"
)

type Submission struct {
	ID          uint64
	BountyID    uint64
	Contributor address
	ProofURL    string
	Summary     string
	CreatedAt   int64
}

type MilestonePayout struct {
	SubmissionID uint64
	Recipient    address
	AmountUGN    int64
	Memo         string
	PaidAtHeight int64
}

type Bounty struct {
	ID             uint64
	Sponsor        address
	Arbiter        address // Optional neutral resolver; zero/empty means sponsor-only
	Title          string
	SpecURL        string
	Tags           string
	Escrow         chain.Coins
	InitialUGN     int64
	PaidOutUGN     int64
	DeadlineHeight int64
	Status         string
	Winner         address
	WinningSubID   uint64
	CreatedHeight  int64
	Submissions    []*Submission
	Milestones     []*MilestonePayout
}

type BuilderStats struct {
	Addr            address
	BountiesWon     uint64
	MilestonesPaid  uint64
	TotalEarnedUGN  int64
	SubmissionsMade uint64
}

var (
	nextBountyID     uint64 = 1
	nextSubmissionID uint64 = 1
	bounties                = avl.NewTree() // padded uint64 key -> *Bounty
	builders                = avl.NewTree() // address string -> *BuilderStats
	totalEscrowedUGN int64
	totalPaidOutUGN  int64
)

func padID(id uint64) string {
	s := strconv.FormatUint(id, 10)
	for len(s) < 12 {
		s = "0" + s
	}
	return s
}

func getOrCreateBuilder(addr address) *BuilderStats {
	key := addr.String()
	if raw := builders.Get(key); raw != nil {
		return raw.(*BuilderStats)
	}
	st := &BuilderStats{Addr: addr}
	builders.Set(key, st)
	return st
}

func isAuthorizedResolver(b *Bounty, caller address) bool {
	if caller == b.Sponsor {
		return true
	}
	if b.Arbiter != "" && caller == b.Arbiter {
		return true
	}
	return false
}

// CreateBounty locks sent ugnot coins in realm escrow and publishes a new bounty.
func CreateBounty(cur realm, title, specURL, tags string, durationBlocks int64) uint64 {
	return CreateBountyWithArbiter(cur, title, specURL, tags, durationBlocks, "")
}

// CreateBountyWithArbiter locks sent ugnot coins in realm escrow and optionally
// designates an independent arbiter who can resolve disputes or release escrow.
func CreateBountyWithArbiter(cur realm, title, specURL, tags string, durationBlocks int64, arbiter address) uint64 {
	title = strings.TrimSpace(title)
	specURL = strings.TrimSpace(specURL)
	if title == "" {
		panic("title cannot be empty")
	}
	if durationBlocks <= 0 {
		panic("durationBlocks must be positive")
	}

	sent := unsafe.OriginSend()
	ugnotAmt := sent.AmountOf("ugnot")
	if len(sent) == 0 || ugnotAmt <= 0 {
		panic("must attach positive ugnot escrow to create a bounty")
	}

	sponsor := cur.Previous().Address()
	nowHeight := runtime.ChainHeight()
	id := nextBountyID
	nextBountyID++

	b := &Bounty{
		ID:             id,
		Sponsor:        sponsor,
		Arbiter:        arbiter,
		Title:          title,
		SpecURL:        specURL,
		Tags:           normalizeTags(tags),
		Escrow:         sent,
		InitialUGN:     ugnotAmt,
		DeadlineHeight: nowHeight + durationBlocks,
		Status:         StatusOpen,
		CreatedHeight:  nowHeight,
		Submissions:    make([]*Submission, 0),
		Milestones:     make([]*MilestonePayout, 0),
	}

	bounties.Set(padID(id), b)
	totalEscrowedUGN += ugnotAmt

	chain.Emit(
		"BountyCreated",
		"id", strconv.FormatUint(id, 10),
		"sponsor", sponsor.String(),
		"arbiter", arbiter.String(),
		"escrow", sent.String(),
	)
	return id
}

// TopUpBounty allows any community supporter to add extra ugnot funding to an open bounty.
func TopUpBounty(cur realm, bountyID uint64) {
	b := mustGetBounty(bountyID)
	if b.Status != StatusOpen {
		panic("bounty is not open")
	}
	sent := unsafe.OriginSend()
	ugnotAmt := sent.AmountOf("ugnot")
	if len(sent) == 0 || ugnotAmt <= 0 {
		panic("must send positive ugnot to top up bounty")
	}
	b.Escrow = b.Escrow.Add(sent)
	totalEscrowedUGN += ugnotAmt

	chain.Emit(
		"BountyToppedUp",
		"id", strconv.FormatUint(bountyID, 10),
		"funder", cur.Previous().Address().String(),
		"added", sent.String(),
	)
}

// SubmitWork records a verifiable contribution link against an open bounty.
func SubmitWork(cur realm, bountyID uint64, proofURL, summary string) uint64 {
	b := mustGetBounty(bountyID)
	if b.Status != StatusOpen {
		panic("bounty is not open")
	}
	proofURL = strings.TrimSpace(proofURL)
	summary = strings.TrimSpace(summary)
	if proofURL == "" || summary == "" {
		panic("proofURL and summary are required")
	}

	caller := cur.Previous().Address()
	if caller == b.Sponsor {
		panic("sponsor cannot submit to their own bounty")
	}
	if b.Arbiter != "" && caller == b.Arbiter {
		panic("arbiter cannot submit to a bounty they arbitrate")
	}

	subID := nextSubmissionID
	nextSubmissionID++

	sub := &Submission{
		ID:          subID,
		BountyID:    bountyID,
		Contributor: caller,
		ProofURL:    proofURL,
		Summary:     summary,
		CreatedAt:   runtime.ChainHeight(),
	}
	b.Submissions = append(b.Submissions, sub)

	st := getOrCreateBuilder(caller)
	st.SubmissionsMade++

	chain.Emit(
		"WorkSubmitted",
		"bountyID", strconv.FormatUint(bountyID, 10),
		"submissionID", strconv.FormatUint(subID, 10),
		"contributor", caller.String(),
	)
	return subID
}

// PayMilestone releases a partial ugnot milestone payout from escrow to a
// contributor while keeping the bounty OPEN for remaining deliverables.
// If amountUGN equals the entire remaining escrow, the bounty automatically closes as COMPLETED.
func PayMilestone(cur realm, bountyID, submissionID uint64, amountUGN int64, memo string) {
	b := mustGetBounty(bountyID)
	if b.Status != StatusOpen {
		panic("bounty is not open")
	}
	caller := cur.Previous().Address()
	if !isAuthorizedResolver(b, caller) {
		panic("only the sponsor or designated arbiter can release milestones")
	}
	if amountUGN <= 0 {
		panic("milestone payout must be positive")
	}
	remaining := b.Escrow.AmountOf("ugnot")
	if amountUGN > remaining {
		panic("milestone payout exceeds remaining escrow")
	}

	sub := findSubmission(b, submissionID)
	if sub == nil {
		panic("submission not found for this bounty")
	}

	payout := chain.Coins{{Denom: "ugnot", Amount: amountUGN}}
	newRemaining := remaining - amountUGN

	// Checks-Effects-Interactions
	if newRemaining == 0 {
		b.Escrow = chain.Coins{}
		b.Status = StatusCompleted
		b.Winner = sub.Contributor
		b.WinningSubID = sub.ID
	} else {
		b.Escrow = chain.Coins{{Denom: "ugnot", Amount: newRemaining}}
	}
	b.PaidOutUGN += amountUGN
	b.Milestones = append(b.Milestones, &MilestonePayout{
		SubmissionID: sub.ID,
		Recipient:    sub.Contributor,
		AmountUGN:    amountUGN,
		Memo:         strings.TrimSpace(memo),
		PaidAtHeight: runtime.ChainHeight(),
	})
	totalPaidOutUGN += amountUGN

	st := getOrCreateBuilder(sub.Contributor)
	st.MilestonesPaid++
	st.TotalEarnedUGN += amountUGN
	if newRemaining == 0 {
		st.BountiesWon++
	}

	bnk := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	bnk.SendCoins(cur.Address(), sub.Contributor, payout)

	chain.Emit(
		"MilestonePaid",
		"bountyID", strconv.FormatUint(bountyID, 10),
		"submissionID", strconv.FormatUint(sub.ID, 10),
		"recipient", sub.Contributor.String(),
		"amount", payout.String(),
	)
}

// ApproveAndPay lets the bounty sponsor (or designated arbiter) accept a winning
// submission and atomically transfer all remaining escrowed coins to the contributor.
func ApproveAndPay(cur realm, bountyID, submissionID uint64) {
	b := mustGetBounty(bountyID)
	if b.Status != StatusOpen {
		panic("bounty is not open")
	}
	caller := cur.Previous().Address()
	if !isAuthorizedResolver(b, caller) {
		panic("only the sponsor or designated arbiter can approve and release escrow")
	}

	winnerSub := findSubmission(b, submissionID)
	if winnerSub == nil {
		panic("submission not found for this bounty")
	}

	payout := b.Escrow
	ugnotAmt := payout.AmountOf("ugnot")

	// Update state before external transfer (Checks-Effects-Interactions)
	b.Status = StatusCompleted
	b.Winner = winnerSub.Contributor
	b.WinningSubID = winnerSub.ID
	b.Escrow = chain.Coins{}
	b.PaidOutUGN += ugnotAmt
	totalPaidOutUGN += ugnotAmt

	st := getOrCreateBuilder(winnerSub.Contributor)
	st.BountiesWon++
	st.TotalEarnedUGN += ugnotAmt

	bnk := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	bnk.SendCoins(cur.Address(), winnerSub.Contributor, payout)

	chain.Emit(
		"BountyPaid",
		"bountyID", strconv.FormatUint(bountyID, 10),
		"winner", winnerSub.Contributor.String(),
		"payout", payout.String(),
		"resolver", caller.String(),
	)
}

// CancelBounty lets the sponsor cancel and reclaim escrow ONLY if no builder has
// submitted work yet, preventing bait-and-switch cancellations after work is delivered.
func CancelBounty(cur realm, bountyID uint64) {
	b := mustGetBounty(bountyID)
	if b.Status != StatusOpen {
		panic("bounty is not open")
	}
	caller := cur.Previous().Address()
	if caller != b.Sponsor {
		panic("only the bounty sponsor can cancel")
	}
	if len(b.Submissions) > 0 || len(b.Milestones) > 0 {
		panic("cannot cancel bounty after submissions or milestone payouts exist")
	}

	refund := b.Escrow
	b.Status = StatusCancelled
	b.Escrow = chain.Coins{}

	bnk := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	bnk.SendCoins(cur.Address(), b.Sponsor, refund)

	chain.Emit(
		"BountyCancelled",
		"bountyID", strconv.FormatUint(bountyID, 10),
		"sponsor", b.Sponsor.String(),
		"amount", refund.String(),
	)
}

// RefundExpired returns remaining escrowed coins to the sponsor after the deadline
// height if no final winning submission closed the bounty.
func RefundExpired(cur realm, bountyID uint64) {
	b := mustGetBounty(bountyID)
	if b.Status != StatusOpen {
		panic("bounty is not open")
	}
	caller := cur.Previous().Address()
	if caller != b.Sponsor {
		panic("only the bounty sponsor can claim an expired refund")
	}
	nowHeight := runtime.ChainHeight()
	if nowHeight <= b.DeadlineHeight {
		panic(ufmt.Sprintf("bounty has not expired yet (current=%d, deadline=%d)", nowHeight, b.DeadlineHeight))
	}

	refund := b.Escrow
	b.Status = StatusRefunded
	b.Escrow = chain.Coins{}

	bnk := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	bnk.SendCoins(cur.Address(), b.Sponsor, refund)

	chain.Emit(
		"BountyRefunded",
		"bountyID", strconv.FormatUint(bountyID, 10),
		"sponsor", b.Sponsor.String(),
		"amount", refund.String(),
	)
}

func mustGetBounty(id uint64) *Bounty {
	raw := bounties.Get(padID(id))
	if raw == nil {
		panic(ufmt.Sprintf("bounty #%d not found", id))
	}
	return raw.(*Bounty)
}

func findSubmission(b *Bounty, submissionID uint64) *Submission {
	for _, s := range b.Submissions {
		if s.ID == submissionID {
			return s
		}
	}
	return nil
}

func normalizeTags(raw string) string {
	parts := strings.Split(raw, ",")
	clean := make([]string, 0, len(parts))
	for _, p := range parts {
		t := strings.ToLower(strings.TrimSpace(p))
		if t != "" {
			clean = append(clean, t)
		}
	}
	return strings.Join(clean, ",")
}

func bountyHasTag(b *Bounty, target string) bool {
	target = strings.ToLower(strings.TrimSpace(target))
	if target == "" || b.Tags == "" {
		return false
	}
	for _, t := range strings.Split(b.Tags, ",") {
		if strings.TrimSpace(t) == target {
			return true
		}
	}
	return false
}

// GetBountySummary returns a machine-readable summary string for cross-realm callers.
func GetBountySummary(bountyID uint64) string {
	b := mustGetBounty(bountyID)
	return ufmt.Sprintf("#%d | %s | %s | Escrow=%s | Paid=%dugnot | Submissions=%d", b.ID, b.Status, b.Title, b.Escrow.String(), b.PaidOutUGN, len(b.Submissions))
}

// GetBuilderReputation exposes verified on-chain completions for other realms to import and compose.
func GetBuilderReputation(addr address) (bountiesWon uint64, totalEarnedUGN int64, submissionsMade uint64) {
	raw := builders.Get(addr.String())
	if raw == nil {
		return 0, 0, 0
	}
	st := raw.(*BuilderStats)
	return st.BountiesWon, st.TotalEarnedUGN, st.SubmissionsMade
}

// ListOpenBountyIDs returns all currently OPEN bounty IDs for cross-realm indexing/composition.
func ListOpenBountyIDs() []uint64 {
	ids := make([]uint64, 0)
	bounties.Iterate("", "", func(_ string, val any) bool {
		b := val.(*Bounty)
		if b.Status == StatusOpen {
			ids = append(ids, b.ID)
		}
		return false
	})
	return ids
}

// Stats returns aggregate board counters for cross-realm dashboards.
func Stats() (totalBounties int, escrowedUGN int64, paidOutUGN int64, totalBuilders int) {
	return bounties.Size(), totalEscrowedUGN, totalPaidOutUGN, builders.Size()
}
