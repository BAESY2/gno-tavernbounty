package tavernbounty

import (
	"chain"
	"chain/banker"
	"strings"
	"testing"
)

func assertPanics(t *testing.T, label string, fn func()) {
	t.Helper()
	if r := revive(fn); r == nil {
		t.Fatalf("expected panic for %s, but did not panic", label)
	}
}

func TestRenderEmptyHome(t *testing.T) {
	out := Render("")
	if !strings.Contains(out, "TavernBounty") {
		t.Fatalf("expected title in rendered output, got: %s", out)
	}
	if !strings.Contains(out, "No bounties posted yet") {
		t.Fatalf("expected empty notice, got: %s", out)
	}
}

func TestBountyLifecycleTopUpAndReputation(cur realm, t *testing.T) {
	sponsor := address("g1sponsor00000000000000000000000000000001")
	funder := address("g1funder000000000000000000000000000000003")
	builder := address("g1builder00000000000000000000000000000002")

	testing.IssueCoins(cur.Address(), chain.Coins{{Denom: "ugnot", Amount: 7000000}})

	testing.SetRealm(testing.NewUserRealm(sponsor))
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 5000000}})
	id := CreateBounty(cross(cur), "Build Onyx Indexer", "https://github.com/example/spec", "Indexer, Go", 1000)
	if id != 1 {
		t.Fatalf("expected bounty id 1, got %d", id)
	}

	testing.SetRealm(testing.NewUserRealm(funder))
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 2000000}})
	TopUpBounty(cross(cur), id)

	testing.SetRealm(testing.NewUserRealm(builder))
	testing.SetOriginSend(chain.Coins{})
	subID := SubmitWork(cross(cur), id, "https://github.com/example/pr/1", "Implemented full AVL indexer with tests")
	if subID != 1 {
		t.Fatalf("expected submission id 1, got %d", subID)
	}

	testing.SetRealm(testing.NewUserRealm(sponsor))
	ApproveAndPay(cross(cur), id, subID)

	won, earned, subs := GetBuilderReputation(builder)
	if won != 1 || earned != 7000000 || subs != 1 {
		t.Fatalf("unexpected reputation: won=%d earned=%d subs=%d", won, earned, subs)
	}

	ro := banker.NewReadonlyBanker()
	if got := ro.GetCoin(builder, "ugnot"); got != 7000000 {
		t.Fatalf("expected builder ugnot balance 7000000, got %d", got)
	}

	if !strings.Contains(Render("completed"), "Build Onyx Indexer") {
		t.Fatalf("expected bounty in completed route")
	}
	if !strings.Contains(Render("tag/indexer"), "Build Onyx Indexer") {
		t.Fatalf("expected bounty in tag/indexer route")
	}
	if !strings.Contains(Render("leaderboard"), "#1") {
		t.Fatalf("expected ranked leaderboard")
	}
}

func TestPartialMilestonePayoutAndArbiterResolution(cur realm, t *testing.T) {
	sponsor := address("g1sponsor00000000000000000000000000000010")
	arbiter := address("g1arbiter00000000000000000000000000000011")
	builder := address("g1builder00000000000000000000000000000012")

	testing.IssueCoins(cur.Address(), chain.Coins{{Denom: "ugnot", Amount: 10000000}})

	testing.SetRealm(testing.NewUserRealm(sponsor))
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 10000000}})
	id := CreateBountyWithArbiter(cross(cur), "GnoWeb Explorer Plugin", "https://github.com/example/plugin", "gnoweb,ui", 500, arbiter)

	testing.SetRealm(testing.NewUserRealm(builder))
	testing.SetOriginSend(chain.Coins{})
	subID := SubmitWork(cross(cur), id, "https://github.com/example/pr/2", "Milestone 1 architecture + final PR")

	// Sponsor pays Milestone 1 (4M ugnot), bounty stays OPEN with 6M left
	testing.SetRealm(testing.NewUserRealm(sponsor))
	PayMilestone(cross(cur), id, subID, 4000000, "Milestone 1: Core parser")

	if !strings.Contains(GetBountySummary(id), StatusOpen) {
		t.Fatalf("expected bounty to remain OPEN after partial milestone")
	}

	// Designated Arbiter resolves final 6M payout
	testing.SetRealm(testing.NewUserRealm(arbiter))
	ApproveAndPay(cross(cur), id, subID)

	ro := banker.NewReadonlyBanker()
	if got := ro.GetCoin(builder, "ugnot"); got != 10000000 {
		t.Fatalf("expected total 10000000 ugnot for builder, got %d", got)
	}
	detail := Render("bounty/" + "2")
	if !strings.Contains(detail, "Milestone 1: Core parser") || !strings.Contains(detail, arbiter.String()) {
		t.Fatalf("expected milestone and arbiter in detail render: %s", detail)
	}
}

func TestCancelBountyBeforeSubmissions(cur realm, t *testing.T) {
	sponsor := address("g1sponsor00000000000000000000000000000020")
	testing.IssueCoins(cur.Address(), chain.Coins{{Denom: "ugnot", Amount: 2500000}})

	testing.SetRealm(testing.NewUserRealm(sponsor))
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 2500000}})
	id := CreateBounty(cross(cur), "Cancelable Draft Bounty", "https://github.com/example/draft", "draft", 200)

	CancelBounty(cross(cur), id)

	ro := banker.NewReadonlyBanker()
	if got := ro.GetCoin(sponsor, "ugnot"); got != 2500000 {
		t.Fatalf("expected sponsor refunded 2500000 ugnot on cancel, got %d", got)
	}
	if !strings.Contains(GetBountySummary(id), StatusCancelled) {
		t.Fatalf("expected CANCELLED status")
	}
}

func TestRefundExpiredBounty(cur realm, t *testing.T) {
	sponsor := address("g1sponsor00000000000000000000000000000009")
	testing.IssueCoins(cur.Address(), chain.Coins{{Denom: "ugnot", Amount: 3000000}})

	testing.SetRealm(testing.NewUserRealm(sponsor))
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 3000000}})
	id := CreateBounty(cross(cur), "Expired Audit Bounty", "https://github.com/example/audit", "security", 10)

	testing.SkipHeights(15)
	testing.SetRealm(testing.NewUserRealm(sponsor))
	RefundExpired(cross(cur), id)

	ro := banker.NewReadonlyBanker()
	if got := ro.GetCoin(sponsor, "ugnot"); got != 3000000 {
		t.Fatalf("expected sponsor refunded 3000000 ugnot, got %d", got)
	}
	if !strings.Contains(GetBountySummary(id), StatusRefunded) {
		t.Fatalf("expected REFUNDED status")
	}
}

func TestSecurityGuardsPanic(cur realm, t *testing.T) {
	sponsor := address("g1sponsor00000000000000000000000000000030")
	attacker := address("g1attack00000000000000000000000000000031")
	builder := address("g1builder00000000000000000000000000000032")

	testing.IssueCoins(cur.Address(), chain.Coins{{Denom: "ugnot", Amount: 4000000}})

	testing.SetRealm(testing.NewUserRealm(sponsor))
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 4000000}})
	id := CreateBounty(cross(cur), "Security Invariant Check", "https://github.com/example/sec", "security", 500)

	// Sponsor cannot self-submit
	assertPanics(t, "sponsor self-submit", func() {
		SubmitWork(cross(cur), id, "https://example.com/self", "Self")
	})

	// Builder submits legitimately
	testing.SetRealm(testing.NewUserRealm(builder))
	testing.SetOriginSend(chain.Coins{})
	subID := SubmitWork(cross(cur), id, "https://example.com/pr", "Valid submission")

	// Sponsor cannot cancel after a builder submitted work
	testing.SetRealm(testing.NewUserRealm(sponsor))
	assertPanics(t, "cancel after submission", func() {
		CancelBounty(cross(cur), id)
	})

	// Attacker cannot approve and steal funds
	testing.SetRealm(testing.NewUserRealm(attacker))
	assertPanics(t, "unauthorized approve", func() {
		ApproveAndPay(cross(cur), id, subID)
	})

	// Open bounty shows up in ListOpenBountyIDs
	openIDs := ListOpenBountyIDs()
	found := false
	for _, oid := range openIDs {
		if oid == id {
			found = true
		}
	}
	if !found {
		t.Fatalf("expected bounty #%d in ListOpenBountyIDs", id)
	}
}
