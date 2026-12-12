import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { buildChangelog, repositoryURL } from "./changelog.mjs";

function repo(t) {
  const dir = mkdtempSync(join(tmpdir(), "keely-changelog-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const git = (...args) => execFileSync("git", args, { cwd: dir, encoding: "utf8" });
  git("init", "-q", "-b", "main");
  git("config", "user.email", "test@example.com");
  git("config", "user.name", "Test");
  git("remote", "add", "origin", "git@github.com:Owner/Repo.git");
  const commit = (message) => git("commit", "-q", "--allow-empty", "-m", message);
  return { git, commit };
}

const env = {};
const summary = (changelog) =>
  changelog.releases.map((r) => [r.version, r.sections.map((s) => [s.title, s.entries.map((e) => (e.scope ? `${e.scope}: ${e.subject}` : e.subject))])]);

test("groups each release's commits like the GitHub release notes, newest first", (t) => {
  const { git, commit } = repo(t);
  commit("chore: initialize repository");
  git("tag", "0.0.1");
  commit("feat(keyboard): add the keyboard\n\nProse.\n\nfix(emoji): find flags\n\nperf: faster startup");
  commit("docs: write the README");
  git("tag", "0.9.0");
  commit('Revert "feat(keyboard): add the keyboard"');
  commit("feat(app)!: drop iOS 25");
  commit("fix: keep taps\n\nBREAKING CHANGE: settings are reset\nafter updating.");
  git("tag", "0.10.0");
  commit("feat: unreleased work");

  const changelog = buildChangelog(git("rev-parse", "--show-toplevel").trim(), env);

  assert.equal(changelog.repositoryURL, "https://github.com/Owner/Repo");
  assert.equal(changelog.releases[0].url, "https://github.com/Owner/Repo/releases/tag/0.10.0");
  assert.deepEqual(summary(changelog), [
    ["0.10.0", [
      ["Breaking Changes", ["settings are reset after updating.", "app: drop iOS 25"]],
      ["Features", ["app: drop iOS 25"]],
      ["Bug Fixes", ["keep taps"]],
      ["Reverts", ["feat(keyboard): add the keyboard"]],
    ]],
    ["0.9.0", [
      ["Features", ["keyboard: add the keyboard"]],
      ["Bug Fixes", ["emoji: find flags"]],
      ["Performance Improvements", ["faster startup"]],
    ]],
  ]);
});

test("prefers the GitHub Actions repository over the origin remote", (t) => {
  const { git } = repo(t);
  const cwd = git("rev-parse", "--show-toplevel").trim();
  assert.equal(repositoryURL(cwd, { GITHUB_SERVER_URL: "https://github.com", GITHUB_REPOSITORY: "a/b" }), "https://github.com/a/b");
  git("remote", "set-url", "origin", "https://github.com/Owner/Other.git");
  assert.equal(repositoryURL(cwd, {}), "https://github.com/Owner/Other");
});
