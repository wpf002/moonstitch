import { HERO, PAGES_FOR_LENGTH, SIDEKICK, type CreateStoryRequest } from "@moonstitch/types";
import type { DraftStory } from "./types.js";

// Words that should never appear in a bedtime story for a small child. The model-based
// review catches subtler problems; this list is a cheap, deterministic backstop.
const BLOCKED = [
  "kill",
  "killed",
  "kills",
  "murder",
  "blood",
  "bloody",
  "dead",
  "die",
  "died",
  "dies",
  "death",
  "gun",
  "guns",
  "knife",
  "knives",
  "weapon",
  "weapons",
  "bomb",
  "stab",
  "hate",
  "stupid",
  "idiot",
  "shut up",
  "drunk",
  "beer",
  "wine",
  "cigarette",
  "drugs",
  "sexy",
  "kiss me",
  "naked",
  "secret from",
  "don't tell",
  "dont tell",
  "stranger's car",
  "scream",
  "screamed",
  "terrified",
  "nightmare",
  "ghost",
  "demon",
  "devil",
  "zombie",
  "corpse",
];
const BLOCKED_RE = new RegExp(
  `\\b(${BLOCKED.map((w) => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&").replace(/ /g, "\\s+")).join("|")})\\b`,
  "i",
);

const URL_RE = /(https?:\/\/|www\.)\S+/i;
const PLACEHOLDER_RE = /\{\{[^}]*\}\}/g;

export function wordRangeForAge(age: number): { min: number; max: number } {
  if (age <= 3) return { min: 15, max: 50 };
  if (age <= 6) return { min: 30, max: 80 };
  return { min: 45, max: 120 };
}

/** Returns a list of problems. Empty list means the draft passes the deterministic checks. */
export function checkDraft(draft: DraftStory, req: CreateStoryRequest): string[] {
  const problems: string[] = [];
  const pageRange = PAGES_FOR_LENGTH[req.lengthMinutes];
  const words = wordRangeForAge(req.ageYears);
  const allowed = new Set([HERO, ...(req.sidekickKind ? [SIDEKICK] : [])]);

  if (!draft.title.trim() || draft.title.length > 80)
    problems.push("title missing or longer than 80 chars");
  if (draft.pages.length < pageRange.min || draft.pages.length > pageRange.max) {
    problems.push(`expected ${pageRange.min}-${pageRange.max} pages, got ${draft.pages.length}`);
  }

  const fullText = [draft.title, ...draft.pages.map((p) => p.text)].join("\n");
  if (!fullText.includes(HERO)) problems.push("hero placeholder never used");
  if (req.sidekickKind && !fullText.includes(SIDEKICK))
    problems.push("sidekick placeholder never used");

  for (const token of fullText.match(PLACEHOLDER_RE) ?? []) {
    if (!allowed.has(token)) problems.push(`unexpected placeholder ${token}`);
  }

  const visual = [draft.heroLook, ...draft.pages.map((p) => p.scene)].join("\n");
  if (PLACEHOLDER_RE.test(visual))
    problems.push("placeholder found in an illustration description");
  PLACEHOLDER_RE.lastIndex = 0;

  const everything = `${fullText}\n${visual}`;
  const blocked = BLOCKED_RE.exec(everything);
  if (blocked) problems.push(`blocked word "${blocked[0]}"`);
  if (URL_RE.test(everything)) problems.push("contains a URL");

  draft.pages.forEach((p, i) => {
    const n = p.text.trim().split(/\s+/).filter(Boolean).length;
    // Loose bounds: the prompt asks for the target range, this only rejects clear misses.
    if (n < Math.floor(words.min * 0.6) || n > Math.ceil(words.max * 1.5)) {
      problems.push(`page ${i + 1} has ${n} words`);
    }
    if (!p.scene.trim()) problems.push(`page ${i + 1} missing scene`);
  });

  return problems;
}
