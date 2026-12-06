# Gno.land Gnome Tavern Hackathon Submission Kit — TavernBounty

- **Track**: Gno.land Gnome Tavern Hackathon (`$10,000` initial pool: 1st `$2,000`, 2nd `$1,000`, 14× `$500` Builder Awards + up to `$30,000` retention rewards)
- **Deadline**: Dec 18, 2026 (Payout: Dec 23–24, 2026)
- **Realm Path (`onyx-1`)**: `gno.land/r/g1nrmuxh6x0hrv59vx5v0ue4v2hlsr2hjumazfjt/tavernbounty`
- **Live GnoWeb URL (after deploy)**: `https://onyx.testnets.gno.land/r/g1nrmuxh6x0hrv59vx5v0ue4v2hlsr2hjumazfjt/tavernbounty`

## What It Is
**TavernBounty** is a fully on-chain, zero-middleware Gno Realm bounty escrow, partial milestone settlement, neutral arbiter dispute resolution, and composable contributor reputation registry verified on **Gno v1.8.1** (`gnolang/gno@v1.8.1`) with Interrealm Phase 3 (`cur realm`, `cur.Previous()`, `banker.NewBanker(banker.BankerTypeRealmSend, cur)`, `chain/runtime.ChainHeight()`, `chain/runtime/unsafe.OriginSend()`), `gno.land/p/nt/avl/v0`, and `gno.land/p/nt/ufmt/v0`.

## Core Features
- **Native `ugnot` Escrow & Community Top-Ups**: Sponsors lock `ugnot` via `CreateBounty` / `CreateBountyWithArbiter`, and any supporter can top up an open bounty via `TopUpBounty`.
- **Partial Milestone Payouts (`PayMilestone`)**: Sponsors or designated arbiters can pay verified partial `ugnot` milestones while keeping a bounty `OPEN` for remaining deliverables (automatically closing as `COMPLETED` when remaining escrow reaches zero).
- **Optional Neutral Arbiter Dispute Resolution**: Bounties may specify an independent `arbiter` address empowered to release milestones or finalize payouts—protecting builders against unresponsive sponsors while blocking arbiters from self-submitting.
- **Anti-Rug Safe Cancellation & Block-Height Expiry Refunds**: `CancelBounty` succeeds *only* when zero submissions and zero milestone payouts exist; `RefundExpired` unlocks remaining escrow strictly after `DeadlineHeight`.
- **Checks-Effects-Interactions Settlement**: State updates (`StatusCompleted`, zeroed `Escrow`, builder stats) complete prior to `banker.NewBanker(banker.BankerTypeRealmSend, cur).SendCoins(...)`.
- **Rich GnoWeb UI & Cross-Realm Composability**:
  - Routes: `?` (all), `?open`, `?completed`, `?tag/<name>`, `?bounty/<id>` (with milestone history, submissions, and quick actions), `?leaderboard` (sorted by total verified earnings).
  - Composable APIs: `GetBuilderReputation(addr)`, `GetBountySummary(id)`, `ListOpenBountyIDs()`, `Stats()`.

## Verified `gno test -v .` Output (`gnolang/gno v1.8.1` — 6/6 PASS)
```text
=== RUN   TestRenderEmptyHome
--- PASS: TestRenderEmptyHome (0.00s)
--- GAS:  4214948
=== RUN   TestBountyLifecycleTopUpAndReputation
--- PASS: TestBountyLifecycleTopUpAndReputation (0.01s)
--- GAS:  18969097
=== RUN   TestPartialMilestonePayoutAndArbiterResolution
--- PASS: TestPartialMilestonePayoutAndArbiterResolution (0.00s)
--- GAS:  13873361
=== RUN   TestCancelBountyBeforeSubmissions
--- PASS: TestCancelBountyBeforeSubmissions (0.00s)
--- GAS:  2051060
=== RUN   TestRefundExpiredBounty
--- PASS: TestRefundExpiredBounty (0.00s)
--- GAS:  2343944
=== RUN   TestSecurityGuardsPanic
--- PASS: TestSecurityGuardsPanic (0.00s)
--- GAS:  2148108
ok      . 	1.28s
```

## One-Command Deploy to `onyx-1` Testnet
1. Request free `onyx-1` testnet `ugnot` at **https://faucet.gno.land** for address:
   `g1nrmuxh6x0hrv59vx5v0ue4v2hlsr2hjumazfjt`
2. Run:
   ```powershell
   .\deploy_onyx.ps1
   ```
