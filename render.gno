package tavernbounty

import (
	"sort"
	"strconv"
	"strings"

	"gno.land/p/nt/ufmt/v0"
)

// Render serves a full Markdown web interface directly from Gno.land.
// Routes:
//   ""                 -> Board overview & all bounties
//   "open"             -> Only OPEN bounties
//   "completed"        -> Only COMPLETED bounties
//   "tag/<name>"       -> Bounties filtered by tag
//   "bounty/<id>"      -> Bounty specification, escrow, milestones, submissions & CLI actions
//   "leaderboard"      -> Verified builder earnings & reputation leaderboard (sorted by earnings)
func Render(path string) string {
	path = strings.Trim(strings.TrimSpace(path), "/")
	if path == "" {
		return renderBoard("", "")
	}
	if path == "open" {
		return renderBoard(StatusOpen, "")
	}
	if path == "completed" {
		return renderBoard(StatusCompleted, "")
	}
	if path == "leaderboard" {
		return renderLeaderboard()
	}
	if strings.HasPrefix(path, "tag/") {
		tag := strings.TrimSpace(strings.TrimPrefix(path, "tag/"))
		return renderBoard("", tag)
	}
	if strings.HasPrefix(path, "bounty/") {
		idStr := strings.TrimPrefix(path, "bounty/")
		id, err := strconv.ParseUint(idStr, 10, 64)
		if err != nil {
			return "# Invalid Bounty ID\n\nExpected `?bounty/<numeric-id>`."
		}
		return renderBounty(id)
	}
	return "# TavernBounty — Route Not Found\n\nAvailable routes: [Home](?) | [Open](?open) | [Completed](?completed) | [Leaderboard](?leaderboard) | `?tag/<tag>` | `?bounty/<id>`"
}

func renderNav() string {
	return "[All Bounties](?) · [Open Only](?open) · [Completed](?completed) · [Builder Leaderboard](?leaderboard)\n\n"
}

func renderBoard(statusFilter, tagFilter string) string {
	var sb strings.Builder
	sb.WriteString("# TavernBounty — Trustless On-Chain Escrow & Reputation Board\n\n")
	sb.WriteString(renderNav())
	sb.WriteString("Native `ugnot` bounty escrow with **partial milestone payouts**, **optional neutral arbiter dispute resolution**, **community top-ups**, **deadline refunds**, and **composable builder reputation** for Gno.land realms.\n\n")
	sb.WriteString(ufmt.Sprintf(
		"**Total Bounties:** %d | **Total Escrowed:** %d ugnot | **Total Paid Out:** %d ugnot | **Verified Builders:** %d\n\n",
		bounties.Size(), totalEscrowedUGN, totalPaidOutUGN, builders.Size(),
	))

	if statusFilter != "" {
		sb.WriteString(ufmt.Sprintf("## Filter: Status = `%s`\n\n", statusFilter))
	} else if tagFilter != "" {
		sb.WriteString(ufmt.Sprintf("## Filter: Tag = `#%s`\n\n", strings.ToLower(tagFilter)))
	}

	if bounties.Size() == 0 {
		sb.WriteString("_No bounties posted yet. Call `CreateBounty(title, specURL, tags, durationBlocks)` with attached `ugnot` to open the first bounty._\n")
		return sb.String()
	}

	var rows strings.Builder
	matched := 0
	bounties.ReverseIterate("", "", func(_ string, val any) bool {
		b := val.(*Bounty)
		if statusFilter != "" && b.Status != statusFilter {
			return false
		}
		if tagFilter != "" && !bountyHasTag(b, tagFilter) {
			return false
		}
		matched++
		escrowStr := b.Escrow.String()
		if escrowStr == "" {
			escrowStr = "0ugnot (settled)"
		}
		tagLinks := formatTagLinks(b.Tags)
		rows.WriteString(ufmt.Sprintf(
			"| #%d | **%s** | [%s](?bounty/%d) | %s | %s | %dugnot | %d | %d |\n",
			b.ID, b.Status, b.Title, b.ID, tagLinks, escrowStr, b.PaidOutUGN, len(b.Submissions), b.DeadlineHeight,
		))
		return false
	})

	if matched == 0 {
		sb.WriteString("_No bounties matched the active filter._\n")
		return sb.String()
	}

	sb.WriteString("| ID | Status | Title | Tags | Remaining Escrow | Paid Out | Submissions | Deadline Block |\n")
	sb.WriteString("|---:|---|---|---|---|---:|---:|---:|\n")
	sb.WriteString(rows.String())
	return sb.String()
}

func formatTagLinks(tags string) string {
	if tags == "" {
		return "-"
	}
	parts := strings.Split(tags, ",")
	out := make([]string, 0, len(parts))
	for _, p := range parts {
		t := strings.TrimSpace(p)
		if t != "" {
			out = append(out, ufmt.Sprintf("[#%s](?tag/%s)", t, t))
		}
	}
	return strings.Join(out, " ")
}

func renderBounty(id uint64) string {
	raw := bounties.Get(padID(id))
	if raw == nil {
		return ufmt.Sprintf("# Bounty #%d Not Found\n\n%s", id, renderNav())
	}
	b := raw.(*Bounty)

	var sb strings.Builder
	sb.WriteString(ufmt.Sprintf("# Bounty #%d: %s\n\n", b.ID, b.Title))
	sb.WriteString(renderNav())
	sb.WriteString(ufmt.Sprintf("- **Status:** `%s`\n", b.Status))
	sb.WriteString(ufmt.Sprintf("- **Sponsor:** `%s`\n", b.Sponsor.String()))
	if b.Arbiter != "" {
		sb.WriteString(ufmt.Sprintf("- **Designated Arbiter:** `%s`\n", b.Arbiter.String()))
	}
	escrowStr := b.Escrow.String()
	if escrowStr == "" {
		escrowStr = "0ugnot"
	}
	sb.WriteString(ufmt.Sprintf("- **Remaining Escrow:** `%s` (Paid Out: `%dugnot`)\n", escrowStr, b.PaidOutUGN))
	sb.WriteString(ufmt.Sprintf("- **Tags:** %s\n", formatTagLinks(b.Tags)))
	if b.SpecURL != "" {
		sb.WriteString(ufmt.Sprintf("- **Specification:** %s\n", b.SpecURL))
	}
	sb.WriteString(ufmt.Sprintf("- **Deadline Height:** `%d` (Created at `%d`)\n", b.DeadlineHeight, b.CreatedHeight))
	if b.Status == StatusCompleted {
		sb.WriteString(ufmt.Sprintf("- **Winner:** `%s` (Submission #%d)\n", b.Winner.String(), b.WinningSubID))
	}

	if len(b.Milestones) > 0 {
		sb.WriteString("\n## Milestone Payouts\n\n")
		sb.WriteString("| Submission | Recipient | Amount | Block | Memo |\n")
		sb.WriteString("|---:|---|---:|---:|---|\n")
		for _, m := range b.Milestones {
			sb.WriteString(ufmt.Sprintf("| #%d | `%s` | %dugnot | %d | %s |\n", m.SubmissionID, m.Recipient.String(), m.AmountUGN, m.PaidAtHeight, m.Memo))
		}
	}

	sb.WriteString("\n## Submissions\n\n")
	if len(b.Submissions) == 0 {
		sb.WriteString(ufmt.Sprintf("_No submissions yet. Call `SubmitWork(%d, proofURL, summary)` to submit your work._\n", b.ID))
	} else {
		for _, s := range b.Submissions {
			sb.WriteString(ufmt.Sprintf("### Submission #%d by `%s` (Block %d)\n", s.ID, s.Contributor.String(), s.CreatedAt))
			sb.WriteString(ufmt.Sprintf("- **Proof:** %s\n", s.ProofURL))
			sb.WriteString(ufmt.Sprintf("- **Summary:** %s\n\n", s.Summary))
		}
	}

	if b.Status == StatusOpen {
		sb.WriteString("\n## Quick Actions\n\n")
		sb.WriteString(ufmt.Sprintf("- **Fund / Top-Up:** `TopUpBounty(%d)` with attached `ugnot`\n", b.ID))
		sb.WriteString(ufmt.Sprintf("- **Submit Solution:** `SubmitWork(%d, \"https://github.com/...\", \"Summary\")`\n", b.ID))
		sb.WriteString(ufmt.Sprintf("- **Partial Milestone Payout (Sponsor/Arbiter):** `PayMilestone(%d, <subID>, <ugnot>, \"Milestone 1\")`\n", b.ID))
		sb.WriteString(ufmt.Sprintf("- **Final Approval (Sponsor/Arbiter):** `ApproveAndPay(%d, <subID>)`\n", b.ID))
	}
	return sb.String()
}

type byEarnings []*BuilderStats

func (a byEarnings) Len() int      { return len(a) }
func (a byEarnings) Swap(i, j int) { a[i], a[j] = a[j], a[i] }
func (a byEarnings) Less(i, j int) bool {
	if a[i].TotalEarnedUGN != a[j].TotalEarnedUGN {
		return a[i].TotalEarnedUGN > a[j].TotalEarnedUGN
	}
	if a[i].BountiesWon != a[j].BountiesWon {
		return a[i].BountiesWon > a[j].BountiesWon
	}
	return a[i].Addr.String() < a[j].Addr.String()
}

func renderLeaderboard() string {
	var sb strings.Builder
	sb.WriteString("# TavernBounty — Verified Builder Reputation Leaderboard\n\n")
	sb.WriteString(renderNav())
	sb.WriteString("Other realms can query any contributor's verified on-chain track record via `GetBuilderReputation(addr)`.\n\n")
	if builders.Size() == 0 {
		sb.WriteString("_No builder activity recorded yet._\n")
		return sb.String()
	}

	list := make([]*BuilderStats, 0, builders.Size())
	builders.Iterate("", "", func(_ string, val any) bool {
		list = append(list, val.(*BuilderStats))
		return false
	})
	sort.Sort(byEarnings(list))

	sb.WriteString("| Rank | Builder Address | Bounties Won | Milestones Paid | Total Earned (ugnot) | Submissions |\n")
	sb.WriteString("|---:|---|---:|---:|---:|---:|\n")
	for idx, st := range list {
		sb.WriteString(ufmt.Sprintf(
			"| #%d | `%s` | %d | %d | %d | %d |\n",
			idx+1, st.Addr.String(), st.BountiesWon, st.MilestonesPaid, st.TotalEarnedUGN, st.SubmissionsMade,
		))
	}
	return sb.String()
}
