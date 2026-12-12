import assert from "node:assert/strict";
import { test } from "node:test";
import { whatsNew } from "./testflight-whats-new.mjs";

test("turns semantic-release notes into plain text", () => {
  const notes = [
    "## [0.4.0](https://github.com/Owner/Repo/compare/0.3.0...0.4.0) (2026-12-12)",
    "",
    "",
    "### ⚠ BREAKING CHANGES",
    "",
    "* settings are reset after updating",
    "",
    "### Features",
    "",
    "* **app:** redesign home screen ([#4](https://github.com/Owner/Repo/issues/4)) ([94dd89f](https://github.com/Owner/Repo/commit/94dd89f3a0e38a979daac07a34527cce430284ac))",
    "  * nested detail",
    "* add a [link](https://example.com) ([abc1234](https://github.com/Owner/Repo/commit/abc1234))",
    "",
  ].join("\n");

  assert.equal(
    whatsNew(notes),
    [
      "⚠ BREAKING CHANGES",
      "",
      "• settings are reset after updating",
      "",
      "Features",
      "",
      "• app: redesign home screen (#4)",
      "  • nested detail",
      "• add a link",
    ].join("\n"),
  );
});

test("keeps What to Test within App Store Connect's 4000 characters", () => {
  const text = whatsNew(`### Fixes\n\n${"* fix something\n".repeat(400)}`);
  assert.ok(text.length <= 4000);
  assert.ok(text.endsWith("…"));
});
