import type { CreateStoryRequest } from "@moonstitch/types";

export interface DraftPage {
  text: string;
  scene: string;
}

export interface DraftStory {
  title: string;
  /** One fixed description of how the hero looks, reused in every illustration. */
  heroLook: string;
  pages: DraftPage[];
}

export interface SafetyVerdict {
  safe: boolean;
  reason: string;
}

/** Writes and reviews stories. The Anthropic implementation lives in anthropic.ts; tests use a fake. */
export interface StoryWriter {
  readonly model: string;
  write(req: CreateStoryRequest, feedback?: string): Promise<DraftStory>;
  review(req: CreateStoryRequest, draft: DraftStory): Promise<SafetyVerdict>;
}

export class GenerationError extends Error {
  constructor(
    message: string,
    readonly problems: string[],
  ) {
    super(message);
  }
}
