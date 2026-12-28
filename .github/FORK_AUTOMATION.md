# Fork automation

- **Fork - Sync Upstream** runs daily at 03:00 Asia/Shanghai, or on demand
  via **Actions > Fork - Sync Upstream > Run workflow** on `main`. It merges
  `dani-garcia/vaultwarden:main` into this fork's `main` only when there are
  new upstream commits. It keeps fork commits, never force-pushes, and stops
  on merge conflicts or a rejected push.
- **Fork - Windows x64 Release** builds the exact synchronized commit with the
  upstream Rust toolchain and the SQLite and MySQL features. It smoke-tests
  the extracted ZIP against MySQL before publishing the ZIP and
  `.sha256` file named `vaultwarden-<upstream-version>-<commit>-windows-x86_64.zip`
  (plus the checksum suffix) to this fork's Releases. Each new build is
  published as a regular release and marked Latest, even when it is a
  main-branch snapshot rather than an upstream tagged release. The ZIP
  does not include the web vault; see the release notes for setup. The MySQL
  client, SQLite, and MSVC runtime are statically linked, so no companion DLL is
  required. The ZIP includes the pinned MariaDB Connector/C source and
  license; rebuild or relink using the Windows workflow at the release commit.

After pushing these workflows to `main`, make sure Actions and the sync
workflow are enabled on the fork. GitHub may delay scheduled runs and
automatically disables schedules in public repositories after 60 days
without repository activity.

For unattended syncing of upstream changes to `.github/workflows/`, add
the repository Actions secret `UPSTREAM_SYNC_TOKEN` under
**Settings > Secrets and variables > Actions**.
Use a fine-grained personal access token restricted to `sxwzxc/vaultwarden`
with **Contents: Read and write** and **Workflows: Read and write**.
Other syncs and all releases use the built-in `GITHUB_TOKEN`. A push using
the personal access token may also trigger the fork's existing push workflows.

To create the first release without waiting for upstream changes, manually
run **Fork - Windows x64 Release** on `main`. If a build or publish job fails
after a successful sync, rerun the failed jobs to retry the same commit.
After pushing a workflow fix, start a new Windows release run on `main` to
use the updated workflow and commit.
If the sync itself hits a conflict, merge upstream manually, push the
resolution to `main`, and run the Windows release workflow there.
