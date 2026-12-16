# Check: container image CVEs (Trivy)

IDs: A03 Software Supply Chain Failures, CICD-SEC-3 Dependency Chain Abuse, Docker Security Cheat Sheet rule #9, IMG-2, IMG-4, SC-1, SC-3.

The platform does not scan tenant images: this check is the customer's own scan.

## 1. Scan

Write the images to `<work>/images.txt`, one reference per line: the app's own image as CI pushes it (`ghcr.io/<owner>/<repo>:<tag>` of the commit you audit, or the tag in the tenant repo's Application, `image.tag` parameter), and every `FROM` image of the Dockerfile's final stage. Then run, in the foreground with the shell tool's timeout set to `0` (the scan can take long and may first wait for another scan):

```bash
bash <skill-dir>/scripts/scan-images.sh <work>/images.txt <work>/trivy
```

Never run Trivy for images yourself: parallel Trivy processes block each other on the cache lock. The script pulls with the human's existing Docker or Podman login (a private GitHub package needs one); it never logs in.

If the script exits non-zero (1: trivy not available, 3: Trivy server did not start), no image was scanned: list every image under "Not checked" with the reason from stderr, and write "Not scanned: <reason>" for the Image CVE details section. An image with status `not scanned (<reason>)` in `summary.tsv` goes under "Not checked" with that reason; never report "none" for it.

## 2. Read the results

- `<work>/trivy/summary.tsv`: status and Critical/High/Medium/Low/fixable counts per image, for the report's image table.
- `<work>/trivy/fixes.tsv`: only with `grep`/`awk` slices (one image, one CVE). Never read `raw/` or the whole file. `fixes.md` becomes the image CVE details file unread (`SKILL.md` step 6).
- A CVE the app's image shares with its base image is fixed by updating the base (`FROM` digest), not in the app: say so in the Fix.
- A CVE in an app package that `dependencies.md` already reports is the same root cause: note it once, under dependencies.

## 3. Findings

Promote a CVE to a finding only after the impact questions of `dependencies.md` section 3 (used, reachable, mitigation, fixed in). In addition:

- Fixable Critical or High CVEs in the final image: the finding names the update (a newer base digest or package version) that fixes them.
- No scan in CI (SC-1, rule #9): the app repo's CI builds and pushes without a vulnerability scan. The hub's workflow snippet in the `lp-deploy` skill scans with Trivy before it pushes.
- No SBOM (SC-3): the pushed image has no SBOM attestation (`sbom: true` in `docker/build-push-action`, or syft). Low.
- Not signed: the image has no signature or provenance (cosign keyless, `provenance: mode=max`). Info: the platform does not verify signatures today, so signing is for the customer's own checks (SC-4 is a COULD).
