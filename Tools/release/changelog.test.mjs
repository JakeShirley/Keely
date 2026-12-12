import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { breakingNotes, buildChangelog, repositoryURL } from "./changelog.mjs";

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

test("keeps every paragraph of a breaking-change note, up to an issue reference", (t) => {
  const { git, commit } = repo(t);
  commit("chore: initialize repository");
  git("tag", "0.0.1");
  commit(
    "feat(app): sync settings with iCloud\n\n" +
      "BREAKING CHANGE: settings move to iCloud\nand local settings are reset.\n\n" +
      "Before updating, export your settings from Keyboard settings.\n\n" +
      "Closes #12",
  );
  git("tag", "1.0.0");

  const [release] = buildChangelog(git("rev-parse", "--show-toplevel").trim(), env).releases;

  assert.deepEqual(release.sections[0], {
    title: "Breaking Changes",
    entries: [{
      scope: "app",
      subject: "settings move to iCloud and local settings are reset.\n\nBefore updating, export your settings from Keyboard settings.",
      commit: release.sections[0].entries[0].commit,
    }],
  });
});

test("leaves out commits reverted in the same release, with all of their entries", (t) => {
  const { git, commit } = repo(t);
  const head = () => git("rev-parse", "HEAD").trim();
  commit("chore: initialize repository");
  git("tag", "0.0.1");
  commit("feat(gif): add stickers");
  const shipped = head();
  git("tag", "0.1.0");
  commit("feat(keyboard): add handwriting\n\nfix(keyboard): keep strokes smooth");
  const reverted = head();
  commit("fix(emoji): find flags");
  commit(`Revert "feat(keyboard): add handwriting"\n\nThis reverts commit ${reverted}.`);
  commit(`Revert "feat(gif): add stickers"\n\nThis reverts commit ${shipped}.`);
  git("tag", "0.2.0");

  const [release] = summary(buildChangelog(git("rev-parse", "--show-toplevel").trim(), env));

  assert.deepEqual(release, ["0.2.0", [
    ["Bug Fixes", ["emoji: find flags"]],
    ["Reverts", ["feat(gif): add stickers"]],
  ]]);
});

test("ends a breaking-change note at any issue reference, but not at a URL", () => {
  const body = (reference) => `BREAKING CHANGE: settings are reset.\n\nExport them first.\n\n${reference}\n\nCo-authored-by: A <a@example.com>`;
  const references = ["Refs: #12", "#12", "Closes Owner/Repo#12", "See gh-12", "Fixes #12, #13", "See https://example.com/migration; Closes #12"];
  for (const reference of references) {
    assert.deepEqual(breakingNotes(body(reference)), ["settings are reset.\n\nExport them first."], reference);
  }
  assert.deepEqual(breakingNotes("BREAKING CHANGE: read https://example.com/docs#12 first"), ["read https://example.com/docs#12 first"]);
  assert.deepEqual(
    breakingNotes("BREAKING CHANGE: settings are reset.\n* BREAKING CHANGE: rebuild the dictionary.\n  breaking-change: export themes\n| Breaking Change re-pair devices"),
    ["settings are reset.", "rebuild the dictionary.", "export themes", "re-pair devices"],
  );
  assert.deepEqual(breakingNotes("BREAKING CHANGE: settings are reset.\r\n\r\nExport them first.\r\n\r\nCloses #12"), ["settings are reset.\n\nExport them first."]);
});
