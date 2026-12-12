// semantic-release plugin: commit-analyzer + release-notes-generator, with
// support for several changelog entries in one commit, and reverted commits
// dropped before they're split (see expand-commits.mjs).
import * as analyzer from "@semantic-release/commit-analyzer";
import * as notes from "@semantic-release/release-notes-generator";
import { expandCommits, filterRevertedCommits } from "./expand-commits.mjs";

export { expandCommits };

const prepare = (commits) => expandCommits(filterRevertedCommits(commits));

export function analyzeCommits(pluginConfig, context) {
  return analyzer.analyzeCommits(pluginConfig, { ...context, commits: prepare(context.commits) });
}

export function generateNotes(pluginConfig, context) {
  return notes.generateNotes(pluginConfig, { ...context, commits: prepare(context.commits) });
}
