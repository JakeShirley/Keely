// semantic-release plugin: commit-analyzer + release-notes-generator, with
// support for several changelog entries in one commit (see expand-commits.mjs).
import * as analyzer from "@semantic-release/commit-analyzer";
import * as notes from "@semantic-release/release-notes-generator";
import { expandCommits } from "./expand-commits.mjs";

export { expandCommits };

export function analyzeCommits(pluginConfig, context) {
  return analyzer.analyzeCommits(pluginConfig, { ...context, commits: expandCommits(context.commits) });
}

export function generateNotes(pluginConfig, context) {
  return notes.generateNotes(pluginConfig, { ...context, commits: expandCommits(context.commits) });
}
