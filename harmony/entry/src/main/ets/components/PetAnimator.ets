export enum PetMood {
  IDLE = 'idle',
  THINKING = 'thinking',
  CHECKING = 'checking',
  NOTING = 'noting',
  NOTIFIED = 'notified',
  READING = 'reading',
  REMINDER_SET = 'reminder_set',
  SLEEPING = 'sleeping',
  WAITING = 'waiting'
}

interface PetFrameSet {
  prefix: string;
  fps: number;
  loop: boolean;
  start: number;
  count: number;
}

const FRAME_SETS: Record<string, PetFrameSet> = {
  [PetMood.IDLE]: { prefix: 'standing', fps: 8, loop: true, start: 2, count: 19 },
  [PetMood.THINKING]: { prefix: 'thinking', fps: 8, loop: true, start: 1, count: 20 },
  [PetMood.CHECKING]: { prefix: 'checking', fps: 8, loop: true, start: 1, count: 13 },
  [PetMood.NOTING]: { prefix: 'noting', fps: 8, loop: false, start: 1, count: 17 },
  [PetMood.NOTIFIED]: { prefix: 'notified', fps: 8, loop: true, start: 1, count: 20 },
  [PetMood.READING]: { prefix: 'reading', fps: 8, loop: true, start: 1, count: 10 },
  [PetMood.REMINDER_SET]: { prefix: 'reminder_set', fps: 8, loop: false, start: 1, count: 20 },
  [PetMood.SLEEPING]: { prefix: 'sleeping', fps: 6, loop: true, start: 3, count: 18 },
  [PetMood.WAITING]: { prefix: 'waiting', fps: 8, loop: true, start: 4, count: 17 }
};

@Component
export struct PetAnimator {
  @State public mood: PetMood = PetMood.IDLE;
  @State private frameIndex: number = 0;
  @State private timerId: number = -1;
  @State private started: boolean = false;

  aboutToAppear(): void {
    if (!this.started) {
      this.started = true;
      this.startAnimation();
    }
  }

  aboutToDisappear(): void {
    this.stopAnimation();
  }

  public setMood(next: PetMood): void {
    if (next === this.mood) {
      return;
    }
    this.mood = next;
    this.frameIndex = 0;
    this.stopAnimation();
    this.startAnimation();
  }

  build() {
    Stack() {
      Image(this.currentFrameResource())
        .width('100%')
        .height('100%')
        .objectFit(ImageFit.Contain)
        .interpolation(ImageInterpolation.None)
    }
    .width('100%')
    .height('100%')
  }

  private pad(num: number): string {
    return num < 10 ? `0${num}` : `${num}`;
  }

  private currentFrameResource(): Resource {
    const set = FRAME_SETS[this.mood];
    const safeIndex = Math.min(this.frameIndex, set.count - 1);
    const frameNumber = set.start + safeIndex;
    const padded = this.pad(frameNumber);
    const name: string = `app.media.${set.prefix}_${padded}`;
    return $r(name);
  }

  private startAnimation(): void {
    const set = FRAME_SETS[this.mood];
    const interval = Math.max(40, Math.floor(1000 / set.fps));
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
    }
    this.timerId = setInterval(() => {
      const next = this.frameIndex + 1;
      if (next >= set.count) {
        if (set.loop) {
          this.frameIndex = 0;
        } else {
          this.frameIndex = set.count - 1;
          this.stopAnimation();
        }
      } else {
        this.frameIndex = next;
      }
    }, interval);
  }

  private stopAnimation(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }
}
