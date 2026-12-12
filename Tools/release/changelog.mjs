#!/usr/bin/env node
// Writes the release history shown in the app (Settings › What's new) as JSON,
// built offline from the release tags and their Conventional Commits, grouped
// the same way as the GitHub release notes (feat, fix, perf, revert; breaking
// changes first). Nothing is committed: the file is generated before each build
// (Tools/release/stamp-build.sh) and is git-ignored.
//
// usage: node Tools/release/changelog.mjs [output.json]   (default: stdout)
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { expandCommits } from "./expand-commits.mjs";

const SECTIONS = [
  ["feat", "Features"],
  ["fix", "Bug Fixes"],
  ["perf", "Performance Improvements"],
  ["revert", "Reverts"],
];
const SEMVER = /^(\d+)\.(\d+)\.(\d+)$/;
const HEADER = /^(\w+)(?:\(([^)]*)\))?(!)?: (.+)$/;
const GITHUB_REVERT = /^Revert "(.+)"$/;
const BREAKING_NOTE = /(?:^|\n)BREAKING[ -]CHANGE:[ \t]*([\s\S]*?)(?:\n\s*\n|$)/;
const FALLBACK_REPOSITORY = "https://github.com/JakeShirley/Keely";

const git = (cwd, ...args) => execFileSync("git", args, { cwd, encoding: "utf8" });

export function repositoryURL(cwd, env = process.env) {
  if (env.GITHUB_SERVER_URL && env.GITHUB_REPOSITORY) return `${env.GITHUB_SERVER_URL}/${env.GITHUB_REPOSITORY}`;
  try {
    const origin = git(cwd, "remote", "get-url", "origin").trim();
    const match = origin.match(/^(?:https:\/\/|git@)([^/:]+)[/:](.+?)(?:\.git)?\/?$/);
    if (match) return `https://${match[1]}/${match[2]}`;
  } catch {}
  return FALLBACK_REPOSITORY;
}

function releaseTags(cwd) {
  const key = (tag) => tag.match(SEMVER).slice(1).map(Number);
  return git(cwd, "tag", "--merged", "HEAD")
    .split("\n")
    .filter((tag) => SEMVER.test(tag))
    .sort((a, b) => {
      const [x, y] = [key(a), key(b)];
      return x[0] - y[0] || x[1] - y[1] || x[2] - y[2];
    });
}

function commitsIn(cwd, range) {
  return git(cwd, "log", "--no-merges", "--format=%H%x1f%s%x1f%b%x1e", range)
    .split("\x1e")
    .map((record) => record.replace(/^\n/, ""))
    .filter(Boolean)
    .map((record) => {
      const [hash, subject, body] = record.split("\x1f");
      return { hash, subject, body: body.trim() };
    });
}

/// One changelog entry per (expanded) commit, or nothing for types that stay
/// out of the release notes (docs, chore, ...).
export function parseCommit(commit) {
  let subject = commit.subject.trim();
  const githubRevert = subject.match(GITHUB_REVERT);
  if (githubRevert) subject = `revert: ${githubRevert[1]}`;
  const header = subject.match(HEADER);
  if (!header) return null;
  const [, type, scope, bang, text] = header;
  const note = (commit.body ?? "").match(BREAKING_NOTE)?.[1].replace(/\s+/g, " ").trim();
  const breaking = bang || note !== undefined ? note || text : null;
  return { type, scope: scope || null, subject: text, breaking, commit: commit.hash.slice(0, 7) };
}

function sortEntries(entries) {
  return entries.sort((a, b) => (a.scope ?? "").localeCompare(b.scope ?? "") || a.subject.localeCompare(b.subject));
}

function sectionsFor(entries) {
  const sections = [];
  const breaking = entries.filter((e) => e.breaking);
  if (breaking.length) {
    sections.push({
      title: "Breaking Changes",
      entries: sortEntries(breaking.map(({ scope, breaking: subject, commit }) => ({ scope, subject, commit }))),
    });
  }
  for (const [type, title] of SECTIONS) {
    const matching = entries.filter((e) => e.type === type).map(({ scope, subject, commit }) => ({ scope, subject, commit }));
    if (matching.length) sections.push({ title, entries: sortEntries(matching) });
  }
  return sections;
}

export function buildChangelog(cwd = process.cwd(), env = process.env) {
  const repository = repositoryURL(cwd, env);
  const tags = releaseTags(cwd);
  const releases = tags.map((tag, i) => {
    const range = i === 0 ? tag : `${tags[i - 1]}..${tag}`;
    const entries = expandCommits(commitsIn(cwd, range)).map(parseCommit).filter(Boolean);
    return {
      version: tag,
      date: git(cwd, "log", "-1", "--format=%cs", tag).trim(),
      url: `${repository}/releases/tag/${tag}`,
      sections: sectionsFor(entries),
    };
  });
  return {
    repositoryURL: repository,
    // Newest first; tags with nothing user-facing (e.g. the 0.0.1 baseline) never got a GitHub release.
    releases: releases.filter((r) => r.sections.length).reverse(),
  };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const json = `${JSON.stringify(buildChangelog(), null, 2)}\n`;
  const output = process.argv[2];
  if (output) writeFileSync(output, json);
  else process.stdout.write(json);
}
