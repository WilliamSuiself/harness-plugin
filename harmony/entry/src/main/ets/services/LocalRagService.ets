import { Entry } from '../model/EntryModel';
import { RetrievedNote } from '../model/ChatModel';

function tokenize(text: string): string[] {
  return text
    .toLowerCase()
    .replace(/[，。！？、；：,.!?;:]/g, ' ')
    .split(/\s+/)
    .flatMap((part) => {
      if (part.length <= 2) {
        return part.length > 0 ? [part] : [];
      }
      const grams: string[] = [];
      for (let i = 0; i < part.length - 1; i++) {
        grams.push(part.substring(i, i + 2));
      }
      return grams;
    });
}

export class LocalRagService {
  retrieve(query: string, entries: Entry[], topK: number = 3): RetrievedNote[] {
    const queryTokens = new Set(tokenize(query));
    if (queryTokens.size === 0) {
      return [];
    }

    return entries
      .map((entry) => {
        const text = `${entry.label} ${entry.value} ${entry.tags.join(' ')}`;
        const docTokens = new Set(tokenize(text));
        let hit = 0;
        queryTokens.forEach((token) => {
          if (docTokens.has(token)) {
            hit++;
          }
        });
        const score = hit / Math.max(queryTokens.size, 1);
        return {
          id: entry.id,
          summary: entry.value.length > 72 ? `${entry.label}：${entry.value.substring(0, 72)}...` : `${entry.label}：${entry.value}`,
          score
        } as RetrievedNote;
      })
      .filter((item) => item.score > 0)
      .sort((a, b) => b.score - a.score)
      .slice(0, topK);
  }
}

export const localRagService = new LocalRagService();
