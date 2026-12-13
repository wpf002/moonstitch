import type { CreateStoryRequest } from "@moonstitch/types";
import { checkDraft } from "./checks.js";
import { GenerationError, type DraftStory, type StoryWriter } from "./types.js";

const MAX_ATTEMPTS = 2;

/**
 * Writes a story and only returns it once it passes both the deterministic checks and
 * the model safety review. One retry with the rejection reason fed back.
 */
export async function generateStory(
  writer: StoryWriter,
  req: CreateStoryRequest,
): Promise<DraftStory> {
  const rejected: string[] = [];
  let feedback: string | undefined;

  for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
    const draft = await writer.write(req, feedback);

    const problems = checkDraft(draft, req);
    if (problems.length > 0) {
      feedback = problems.join("; ");
      rejected.push(`attempt ${attempt}: ${feedback}`);
      continue;
    }

    const verdict = await writer.review(req, draft);
    if (!verdict.safe) {
      feedback = verdict.reason;
      rejected.push(`attempt ${attempt}: review: ${verdict.reason}`);
      continue;
    }

    return draft;
  }

  throw new GenerationError("story did not pass checks", rejected);
}
