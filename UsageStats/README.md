# ReefVista usage statistics – receiver

Receiver of the **voluntary, anonymous usage statistics** of ReefVista, reachable as `https://stats.reefvista.com`. It runs as a
Scaleway Serverless Function in Paris (EU) and stores its data in Scaleway Object Storage. Everything it does is in this folder;
the server side is `Server/Sources/ReefServerLib/UsageStats.swift`. A new field needs the maintainer's decision and a change on
both sides in one pull request.

## What a ReefVista server sends

Only if the user switched the statistics on (off by default), about once a week:

```json
{"id": "<random ID, new each time the statistics are switched on>", "version": "2026.12.0", "installation": "docker",
 "language": "en", "arch": "arm64",
 "uses": {"icp": true, "dosing": true, "ownAdditives": false, "saltNotes": false, "tests": true, "mcp": false, "multipleTanks": false}}
```

The app shows this report before anything is sent.

## What is stored

- One small file per installation, `reports/<id>.json`, overwritten by each report: the fields above without the ID, plus the
  **day** of the last report.
- **No IP address, no request headers, no time of day.** The function does not log reports.
- A file that has not been updated for 90 days is deleted by a lifecycle rule of the bucket.
- Any report with other fields or values is refused (`report.js`).

## Endpoints

| | |
|---|---|
| `POST /v1/report` | one report → `204` |
| `GET /v1/summary` | counts of the installations active in the last 30 days, only with `Authorization: Bearer <SUMMARY_TOKEN>` |

## Develop and deploy

```bash
cd UsageStats && npm test
```

Deploy (maintainer, with the Scaleway CLI `scw` set up): pack `handler.js`, `report.js`, `storage.js` and `package.json` into a
zip and run `scw function deploy namespace-id=<namespace> name=usage-stats runtime=node24 zip-file=<zip> region=fr-par`.
`check-storage.js` tests an API key against the bucket, `summary.sh` shows the counts; both ask for the keys and never print
the secret ones.

No external packages: Node's own `crypto` and `fetch` (Node 22 or later). Settings of the function (secrets): `BUCKET`,
`REGION`, `ACCESS_KEY`, `SECRET_KEY` (an API key that may only use Object Storage), `SUMMARY_TOKEN`.

## License

GPL-3.0-or-later, like the rest of ReefVista.
