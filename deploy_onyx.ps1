$ErrorActionPreference = "Stop"
$ADDR = "g1nrmuxh6x0hrv59vx5v0ue4v2hlsr2hjumazfjt"
$PKGPATH = "gno.land/r/$ADDR/tavernbounty"
$REMOTE = "https://rpc.onyx.testnets.gno.land:443"

Write-Host "Checking onyx-1 balance for $ADDR ..." -ForegroundColor Cyan
$bal = docker run --rm gno-runner:v1.8.1 gnokey query "bank/balances/$ADDR" -remote $REMOTE
Write-Host $bal
if ($bal -notmatch "ugnot") {
  Write-Host "`nNo testnet ugnot yet! Request free onyx-1 tokens at: https://faucet.gno.land" -ForegroundColor Yellow
  Write-Host "Address to paste: $ADDR" -ForegroundColor Green
  exit 1
}

Write-Host "`nRunning gno test -v . ..." -ForegroundColor Cyan
docker run --rm -v "${PWD}:/realm" gno-runner:v1.8.1 gno test -v .

Write-Host "`nDeploying $PKGPATH to onyx-1 ..." -ForegroundColor Cyan
docker run --rm -v "${PWD}:/realm" -v "${PWD}/.gnokey:/gnokey" gno-runner:v1.8.1 sh -c `
  "printf 'tavern2026\n' | gnokey maketx addpkg -pkgpath $PKGPATH -pkgdir /realm -gas-fee 1000000ugnot -gas-wanted 10000000 -broadcast -chainid onyx-1 -remote $REMOTE --home /gnokey --insecure-password-stdin tavern_deployer"

Write-Host "`nDeployed! Live URL (ready in ~20s): https://onyx.testnets.gno.land/r/$ADDR/tavernbounty" -ForegroundColor Green
