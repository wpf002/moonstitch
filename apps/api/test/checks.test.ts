import { describe, expect, it } from "vitest";
import { HERO, SIDEKICK, CreateStoryRequest } from "@moonstitch/types";
import { checkDraft } from "../src/story/checks.js";
import { makeDraft, validRequest } from "./helpers.js";

describe("checkDraft", () => {
  it("passes a good draft", () => {
    expect(checkDraft(makeDraft(validRequest), validRequest)).toEqual([]);
  });

  it("allows shooting stars and ice cream", () => {
    const d = makeDraft(validRequest);
    d.pages[1]!.text += " A shooting star zipped past and everyone wanted ice cream.";
    expect(checkDraft(d, validRequest)).toEqual([]);
  });

  it("requires the hero placeholder", () => {
    const d = makeDraft(validRequest);
    d.title = "The Sleepy Moon";
    d.pages = d.pages.map((p) => ({ ...p, text: p.text.replaceAll(HERO, "Maya") }));
    expect(checkDraft(d, validRequest)).toContain("hero placeholder never used");
  });

  it("requires the sidekick placeholder only when a sidekick was asked for", () => {
    const withSidekick = { ...validRequest, sidekickKind: "dog" };
    expect(checkDraft(makeDraft(validRequest), withSidekick)).toContain(
      "sidekick placeholder never used",
    );
    const d = makeDraft(withSidekick);
    expect(checkDraft(d, withSidekick)).toEqual([]);
    expect(checkDraft(d, validRequest)).toContain(`unexpected placeholder ${SIDEKICK}`);
  });

  it("keeps placeholders out of illustration prompts", () => {
    const d = makeDraft(validRequest);
    d.pages[0]!.scene = `${HERO} waves at the moon.`;
    expect(checkDraft(d, validRequest)).toContain(
      "placeholder found in an illustration description",
    );
  });

  it("catches blocked words, URLs and page counts", () => {
    const d = makeDraft(validRequest, 3);
    d.pages[0]!.text += " Visit www.example.com for more.";
    d.pages[1]!.text += " The dragon wanted to KILL the knight.";
    const problems = checkDraft(d, validRequest);
    expect(problems).toContain("expected 4-6 pages, got 3");
    expect(problems).toContain("contains a URL");
    expect(problems.some((p) => p.startsWith("blocked word"))).toBe(true);
  });
});

describe("CreateStoryRequest", () => {
  it("accepts accented and hyphenated interests", () => {
    const r = CreateStoryRequest.parse({
      ...validRequest,
      interests: ["piñatas", "hide-and-seek", "Grandpa's boat"],
    });
    expect(r.interests).toHaveLength(3);
  });

  it("rejects unknown fields so names can't sneak in", () => {
    expect(() => CreateStoryRequest.parse({ ...validRequest, name: "Leo" })).toThrow();
  });
});
