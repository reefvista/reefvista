#!/usr/bin/env bash
# Creates the key that signs the release archives (Ed25519) and stores it as the repository secret REEFVISTA_SIGNING_KEY.
# The private key goes straight from openssl to GitHub and is not written to disk; the script prints only the public key,
# which belongs into ReleaseSignature.publicKey (Server/Sources/ReefServerLib/ReleaseSignature.swift).
#
#   .github/make-signing-key.sh [owner/repository]     (default reefvista/reefvista; needs openssl 3 or later and gh)
#
# A new key replaces the old one: servers with the old public key then no longer accept the archives for the update button
# (an update by hand still works). Only run it again if the key was lost or exposed.
set -euo pipefail
REPO=${1:-reefvista/reefvista}
command -v gh >/dev/null || { echo "gh not found (https://cli.github.com)"; exit 1; }
openssl genpkey -algorithm ed25519 >/dev/null 2>&1 </dev/null || { echo "This openssl cannot create Ed25519 keys (openssl 3 or later needed)."; exit 1; }

key=$(openssl genpkey -algorithm ed25519)
gh secret set REEFVISTA_SIGNING_KEY --repo "$REPO" <<<"$key"
public=$(openssl pkey -pubout -outform DER <<<"$key" | tail -c 32 | base64)
unset key
echo "Secret REEFVISTA_SIGNING_KEY set in $REPO."
echo "Public key (for ReleaseSignature.publicKey): $public"
