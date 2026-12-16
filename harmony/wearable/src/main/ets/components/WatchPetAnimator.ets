export enum WatchPetMood {
  RIDING = 'riding',
  RUNNING = 'running'
}

interface PetFrameSet {
  prefix: string;
  fps: number;
  start: number;
  count: number;
}

// riding 素材从第 03 帧开始（01/02 帧缺失），running 从第 01 帧开始，和手机侧 PetAnimator 同样的处理方式。
const FRAME_SETS: Record<string, PetFrameSet> = {
  [WatchPetMood.RIDING]: { prefix: 'riding', fps: 8, start: 3, count: 18 },
  [WatchPetMood.RUNNING]: { prefix: 'running', fps: 10, start: 1, count: 20 }
};

/**
 * 手表版宠物小动画：录音中显示"奔跑"，待命时显示"骑行"，
 * 只用这两个状态——屏幕小，不需要手机侧那一整套心情枚举。
 */
@Component
export struct WatchPetAnimator {
  @Prop @Watch('onMoodChange') mood: WatchPetMood = WatchPetMood.RIDING;
  @State private frameIndex: number = 0;
  private timerId: number = -1;

  aboutToAppear(): void {
    this.startAnimation();
  }

  aboutToDisappear(): void {
    this.stopAnimation();
  }

  onMoodChange(): void {
    this.frameIndex = 0;
    this.stopAnimation();
    this.startAnimation();
  }

  build() {
    Image(this.currentFrameResource())
      .width('100%')
      .height('100%')
      .objectFit(ImageFit.Contain)
      .interpolation(ImageInterpolation.None)
  }

  private pad(num: number): string {
    return num < 10 ? `0${num}` : `${num}`;
  }

  private currentFrameResource(): Resource {
    const set = FRAME_SETS[this.mood];
    const safeIndex = Math.min(this.frameIndex, set.count - 1);
    const frameNumber = set.start + safeIndex;
    const name: string = `app.media.${set.prefix}_${this.pad(frameNumber)}`;
    return $r(name);
  }

  private startAnimation(): void {
    const set = FRAME_SETS[this.mood];
    const interval = Math.max(40, Math.floor(1000 / set.fps));
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
    }
    this.timerId = setInterval(() => {
      this.frameIndex = (this.frameIndex + 1) % set.count;
    }, interval);
  }

  private stopAnimation(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }
}
