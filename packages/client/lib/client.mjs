// Client plugin: floating pet UI via shell.overlay slot.
//
// Written in plain JS with React.createElement (no JSX / no TS build step)
// so the Cordis dynamic loader can pull it directly into the browser bundle.
// Host/Client RPC is intentionally left lightweight for this PoC: the UI
// exposes a small panel, and real bridge wiring happens after mounting.

import * as React from 'react';

export const name = 'memorypets-client';
export const inject = ['slots'];

const STATES = {
  standing: {
    label: '站立',
    prefix: '/memorypets-assets/standing/',
    frames: Array.from({ length: 19 }, (_, i) => String(i + 2).padStart(2, '0') + '.png'),
    fps: 10,
  },
  thinking: {
    label: '思考',
    prefix: '/memorypets-assets/thinking/',
    frames: Array.from({ length: 20 }, (_, i) => String(i + 1).padStart(2, '0') + '.png'),
    fps: 12,
  },
  waiting: {
    label: '等待',
    prefix: '/memorypets-assets/waiting/',
    frames: Array.from({ length: 17 }, (_, i) => String(i + 4).padStart(2, '0') + '.png'),
    fps: 8,
  },
  sleeping: {
    label: '睡眠',
    prefix: '/memorypets-assets/sleeping/',
    frames: Array.from({ length: 18 }, (_, i) => String(i + 3).padStart(2, '0') + '.png'),
    fps: 6,
  },
  // ── 场景化"反应"素材（跟 Flutter 陪伴模块 pet_reaction.dart 同一批图）──
  // 不参与下面 IDLE_MOODS 的随机换心情循环，只在对应动作触发时显示：
  //   checking    — 云同步进行中（盯着手机等消息），持续到 cloudSyncing 结束
  //   noting      — 正在保存条目（拿笔记本写字），持续到 adding 结束
  //   reading     — 右侧详情区正在查看一条已有条目（翻书），只读、非编辑态
  //   notified    — 条目保存成功后的一次性反应（拿手机开心大笑），几秒后
  //                 自动回到之前的心情
  //   reminderSet — 云同步成功后的一次性反应（跟 notified 同主题的另一份
  //                 素材，用来区分"本地保存成功"和"云同步成功"这两个不同
  //                 瞬间——参考 Flutter 端"设置提醒成功"vs"提醒触发"的拆法）
  checking: {
    label: '同步中',
    prefix: '/memorypets-assets/checking/',
    frames: Array.from({ length: 13 }, (_, i) => String(i + 1).padStart(2, '0') + '.png'),
    fps: 8,
  },
  noting: {
    label: '记笔记',
    prefix: '/memorypets-assets/noting/',
    frames: Array.from({ length: 17 }, (_, i) => String(i + 1).padStart(2, '0') + '.png'),
    fps: 10,
  },
  reading: {
    label: '翻阅',
    prefix: '/memorypets-assets/reading/',
    frames: Array.from({ length: 10 }, (_, i) => String(i + 1).padStart(2, '0') + '.png'),
    fps: 8,
  },
  notified: {
    label: '开心',
    prefix: '/memorypets-assets/notified/',
    frames: Array.from({ length: 20 }, (_, i) => String(i + 1).padStart(2, '0') + '.png'),
    fps: 12,
  },
  reminderSet: {
    label: '开心2',
    prefix: '/memorypets-assets/reminderSet/',
    frames: Array.from({ length: 20 }, (_, i) => String(i + 1).padStart(2, '0') + '.png'),
    fps: 12,
  },
};

// 只有这几个心情参与"每隔一段随机时间自动切换"的闲置循环——场景化反应
// 素材（checking/noting/reading/notified/reminderSet）由具体动作驱动，
// 不应该在用户什么都没做的时候随机冒出来。
const IDLE_MOODS = ['standing', 'thinking', 'waiting', 'sleeping'];
// 保存/同步成功后短暂"开心"一下就自动收回的时长。
const REACTION_FLASH_MS = 2200;

const h = React.createElement;

const kindNames = { note: '笔记', profile: '个人资料（旧）', work: '工作（旧）', credential: '凭证' };

// ── 轻量 Markdown 渲染（无外部依赖） ──────────────────────────────────
//
// scripts/build-client.mjs 会把 client.mjs 直接转成一个"无打包器"的浏览器
// factory bundle（只支持剥离 `import * as React from 'react'` 这一句，别的
// import 会导致构建报错，见该脚本开头的注释）。这意味着我们不能引入
// markdown-it / marked / react-markdown 之类的第三方包 —— 所有 Markdown
// 解析都得手写。这里只覆盖笔记场景够用的一个子集：
//   块级：# ~ ###### 标题、``` 代码块、> 引用、- / * 无序列表、1. 有序列表、段落
//   行内：**粗体**、*斜体*/_斜体_、`行内代码`、[文本](链接)
// 全部通过 React.createElement 生成元素树（不用 dangerouslySetInnerHTML），
// 天然不会有 XSS 风险。

function mdInline(text, keyPrefix = 'i') {
  const nodes = [];
  const regex = /`([^`]+)`|\*\*([^*]+)\*\*|\*([^*]+)\*|_([^_]+)_|\[([^\]]+)\]\(([^)]+)\)/g;
  let lastIndex = 0;
  let m;
  let key = 0;
  while ((m = regex.exec(text))) {
    if (m.index > lastIndex) nodes.push(text.slice(lastIndex, m.index));
    if (m[1] !== undefined) {
      nodes.push(h('code', {
        key: `${keyPrefix}-${key++}`,
        style: { background: 'rgba(0,0,0,0.06)', borderRadius: 4, padding: '1px 5px', fontSize: '0.92em', fontFamily: 'ui-monospace, SFMono-Regular, Menlo, monospace' },
      }, m[1]));
    } else if (m[2] !== undefined) {
      nodes.push(h('strong', { key: `${keyPrefix}-${key++}` }, m[2]));
    } else if (m[3] !== undefined) {
      nodes.push(h('em', { key: `${keyPrefix}-${key++}` }, m[3]));
    } else if (m[4] !== undefined) {
      nodes.push(h('em', { key: `${keyPrefix}-${key++}` }, m[4]));
    } else if (m[5] !== undefined) {
      nodes.push(h('a', { key: `${keyPrefix}-${key++}`, href: m[6], target: '_blank', rel: 'noreferrer', style: { color: '#4f46e5' } }, m[5]));
    }
    lastIndex = regex.lastIndex;
  }
  if (lastIndex < text.length) nodes.push(text.slice(lastIndex));
  return nodes;
}

function renderMarkdown(source) {
  const text = String(source ?? '');
  if (!text.trim()) {
    return [h('div', { key: 'empty', style: { color: '#9ca3af', fontStyle: 'italic' } }, '（无内容）')];
  }
  const lines = text.replace(/\r\n/g, '\n').split('\n');
  const blocks = [];
  let i = 0;
  let key = 0;
  const headingSize = (level) => [22, 19, 17, 15, 14, 13][level - 1] || 13;

  while (i < lines.length) {
    const line = lines[i];

    if (/^```/.test(line.trim())) {
      const codeLines = [];
      i++;
      while (i < lines.length && !/^```/.test(lines[i].trim())) { codeLines.push(lines[i]); i++; }
      i++; // 跳过收尾的 ```
      blocks.push(h('pre', {
        key: key++,
        style: { background: '#0f172a', color: '#e2e8f0', borderRadius: 8, padding: '10px 12px', overflowX: 'auto', fontSize: 12.5, lineHeight: 1.5, margin: '8px 0' },
      }, h('code', null, codeLines.join('\n'))));
      continue;
    }

    if (!line.trim()) { i++; continue; }

    const headerMatch = line.match(/^(#{1,6})\s+(.*)$/);
    if (headerMatch) {
      const level = headerMatch[1].length;
      blocks.push(h('div', {
        key: key++,
        style: { fontSize: headingSize(level), fontWeight: 700, margin: level === 1 ? '4px 0 10px' : '14px 0 6px', color: '#111827' },
      }, mdInline(headerMatch[2], `h${key}`)));
      i++;
      continue;
    }

    if (/^>\s?/.test(line)) {
      const quoteLines = [];
      while (i < lines.length && /^>\s?/.test(lines[i])) { quoteLines.push(lines[i].replace(/^>\s?/, '')); i++; }
      blocks.push(h('blockquote', {
        key: key++,
        style: { borderLeft: '3px solid #c7d2fe', margin: '8px 0', padding: '2px 12px', color: '#4b5563' },
      }, quoteLines.map((l, idx) => h('div', { key: idx }, mdInline(l, `q${key}-${idx}`)))));
      continue;
    }

    if (/^[-*]\s+/.test(line)) {
      const items = [];
      while (i < lines.length && /^[-*]\s+/.test(lines[i])) { items.push(lines[i].replace(/^[-*]\s+/, '')); i++; }
      blocks.push(h('ul', { key: key++, style: { margin: '6px 0', paddingLeft: 22 } },
        items.map((it, idx) => h('li', { key: idx, style: { marginBottom: 2 } }, mdInline(it, `ul${key}-${idx}`)))));
      continue;
    }

    if (/^\d+\.\s+/.test(line)) {
      const items = [];
      while (i < lines.length && /^\d+\.\s+/.test(lines[i])) { items.push(lines[i].replace(/^\d+\.\s+/, '')); i++; }
      blocks.push(h('ol', { key: key++, style: { margin: '6px 0', paddingLeft: 22 } },
        items.map((it, idx) => h('li', { key: idx, style: { marginBottom: 2 } }, mdInline(it, `ol${key}-${idx}`)))));
      continue;
    }

    const paraLines = [];
    while (
      i < lines.length &&
      lines[i].trim() &&
      !/^```/.test(lines[i].trim()) &&
      !/^#{1,6}\s+/.test(lines[i]) &&
      !/^>\s?/.test(lines[i]) &&
      !/^[-*]\s+/.test(lines[i]) &&
      !/^\d+\.\s+/.test(lines[i])
    ) { paraLines.push(lines[i]); i++; }
    blocks.push(h('p', { key: key++, style: { margin: '6px 0' } },
      paraLines.map((l, idx) => h(React.Fragment, { key: idx },
        mdInline(l, `p${key}-${idx}`),
        idx < paraLines.length - 1 ? h('br', { key: `br${key}-${idx}` }) : null,
      ))));
  }
  return blocks;
}

function useAnimationFrame(stateKey) {
  const state = STATES[stateKey];
  const [idx, setIdx] = React.useState(0);
  React.useEffect(() => {
    setIdx(0);
    if (!state || !state.frames.length) return () => {};
    const interval = 1000 / state.fps;
    let timer = setInterval(() => {
      setIdx((i) => (i + 1) % state.frames.length);
    }, interval);
    return () => clearInterval(timer);
  }, [stateKey]);
  if (!state) return '';
  return state.prefix + state.frames[idx % state.frames.length];
}

// Detect code-words by watching the dsh composer textarea in real time.
// When the user types a code-word we briefly switch the floating pet into
// the "thinking" sprite so the UI itself surfaces the activation — the LLM
// then has no reason to fabricate a "进入直连模式" banner itself.
function useCodeWordDetector(codeWords) {
  React.useEffect(() => {
    if (typeof document === 'undefined') return () => {};
    if (!Array.isArray(codeWords) || codeWords.length === 0) return () => {};
    const words = codeWords.filter(Boolean);
    const re = new RegExp('(' + words.map((w) =>
      String(w).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
    ).join('|') + ')', 'i');

    const onInput = (ev) => {
      const ta = ev.target;
      if (!ta || ta.tagName !== 'TEXTAREA') return;
      const hit = re.test(ta.value || '');
      document.documentElement.dataset.memorypetsGate = hit ? 'open' : 'closed';
    };
    const onBlur = () => {
      document.documentElement.dataset.memorypetsGate = 'closed';
    };
    document.addEventListener('input', onInput, true);
    document.addEventListener('blur', onBlur, true);
    return () => {
      document.removeEventListener('input', onInput, true);
      document.removeEventListener('blur', onBlur, true);
      delete document.documentElement.dataset.memorypetsGate;
    };
  }, [codeWords]);
}

function ShellOverlayComponent() {
  const [stateKey, setStateKey] = React.useState('waiting');
  const [showPanel, setShowPanel] = React.useState(false);
  const [unlocked, setUnlocked] = React.useState(false);
  const [hasEnvelope, setHasEnvelope] = React.useState(true);
  const [password, setPassword] = React.useState('');
  const [setupCodeWord, setSetupCodeWord] = React.useState('');
  const [codeWords, setCodeWords] = React.useState([]);
  const [editCodeWord, setEditCodeWord] = React.useState('');
  const [showEditCodeWords, setShowEditCodeWords] = React.useState(false);
  const [showChangePassword, setShowChangePassword] = React.useState(false);
  const [currentPwd, setCurrentPwd] = React.useState('');
  const [newPwd, setNewPwd] = React.useState('');
  const [confirmPwd, setConfirmPwd] = React.useState('');
  const [error, setError] = React.useState(null);
  const [entries, setEntries] = React.useState([]);
  // Category catalog for the notebook sidebar (工作/生活/学习/个人 + anything
  // the user adds). Synced from the host (which stores it inside the
  // encrypted vault snapshot, see packages/host/lib/vault.mjs), so it stays
  // consistent with the Flutter client and the cloud relay.
  const [categories, setCategories] = React.useState([]);
  const [expanded, setExpanded] = React.useState(false); // 全屏笔记本视图
  // 笔记本弹窗默认只占屏幕中间一块（min(1000px, 92vw) x 86vh），不会跟着浏览器
  // 窗口变大——之前没有真正的"最大化"入口。这里加一个显式开关：关闭时保持原
  // 尺寸（兼容小窗口 / 多面板并排的场景），打开时占满几乎整个视口。
  const [isMaximized, setIsMaximized] = React.useState(false);
  const [selectedCategory, setSelectedCategory] = React.useState(null); // null = 全部
  // 全屏笔记本右侧详情区当前展示的"单个条目" id（不是全部条目的汇总列表）。
  const [viewingId, setViewingId] = React.useState(null);
  const [notebookSearch, setNotebookSearch] = React.useState('');
  const [newCategoryName, setNewCategoryName] = React.useState('');
  // Entry pending delete confirmation (holds the full entry, not just the
  // id, so the confirm dialog can show its label without a re-lookup).
  const [pendingDelete, setPendingDelete] = React.useState(null);
  // 左侧栏的三态（注意：'edit' 不再改变左侧的 UI —— 完整编辑表单已经移到
  // 右侧详情区渲染，见 isEditingViewed；'edit' 态下左侧仍然照常显示类目 +
  // 条目列表，只是当前查看的那一条会在右侧变成可编辑表单）：
  //   collapsed — "＋ 添加条目" 按钮 + 所有条目标题列表（默认）
  //   quick     — 左侧临时换成一个标题输入框，点"创建"后立即转入 edit 态
  //   edit      — editingId 非空，右侧详情区渲染完整编辑表单（类型/标题/
  //               内容/标签/日期）
  const [sidebarFormMode, setSidebarFormMode] = React.useState('collapsed');
  const [editingId, setEditingId] = React.useState(null);
  const [formKind, setFormKind] = React.useState('note');
  const [formLabel, setFormLabel] = React.useState('');
  const [formValue, setFormValue] = React.useState('');
  const [formTags, setFormTags] = React.useState('');
  const [formDueDate, setFormDueDate] = React.useState('');
  const [adding, setAdding] = React.useState(false);
  const [gateOpen, setGateOpen] = React.useState(false);
  const [encryptionEnabled, setEncryptionEnabled] = React.useState(true);
  const [codewordGateEnabled, setCodewordGateEnabled] = React.useState(true);
  const [showEnableEncryption, setShowEnableEncryption] = React.useState(false);
  const [enableEncPwd, setEnableEncPwd] = React.useState('');
  const [enableEncPwd2, setEnableEncPwd2] = React.useState('');
  const [showCloudSync, setShowCloudSync] = React.useState(false);
  const [cloudStatus, setCloudStatus] = React.useState({ loggedIn: false });
  const [cloudServerUrl, setCloudServerUrl] = React.useState('');
  const [cloudUsername, setCloudUsername] = React.useState('');
  const [cloudPassword, setCloudPassword] = React.useState('');
  const [cloudSyncing, setCloudSyncing] = React.useState(false);
  const [cloudMessage, setCloudMessage] = React.useState(null);
  // 定时自动同步：偏好只存本机 localStorage（跟保险柜数据无关，不需要走
  // host 的加密快照），默认关闭、间隔 15 分钟。
  const [autoSyncEnabled, setAutoSyncEnabled] = React.useState(() => {
    try { return localStorage.getItem('memorypets.autoSync.enabled') === '1'; }
    catch { return false; }
  });
  const [autoSyncMinutes, setAutoSyncMinutes] = React.useState(() => {
    try { return Number(localStorage.getItem('memorypets.autoSync.minutes')) || 15; }
    catch { return 15; }
  });
  // 窄面板条目列表默认折叠成标题——只有用户点开的那几条会展开显示全文。
  const [expandedIds, setExpandedIds] = React.useState([]);
  const toggleExpanded = (id) => setExpandedIds((prev) =>
    prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]);
  const imgSrc = useAnimationFrame(stateKey);
  useCodeWordDetector(codeWords);

  // 宠物心情不再靠动画下方 4 个按钮手动切换 —— 改成每隔一段随机时间自动
  // 随机换一个心情（站立/思考/等待/睡眠），营造"自己会动"的感觉。
  // gateOpen（用户正在输入暗语）时 effectiveState 会强制覆盖成 "thinking"，
  // 这里的随机切换互不冲突，只是决定 gate 关闭时默认显示哪个心情。
  React.useEffect(() => {
    const keys = IDLE_MOODS;
    if (keys.length < 2) return () => {};
    let timer;
    const scheduleNext = () => {
      const delay = 8000 + Math.random() * 12000; // 8~20 秒随机间隔
      timer = setTimeout(() => {
        setStateKey((prev) => {
          const choices = keys.filter((k) => k !== prev);
          return choices[Math.floor(Math.random() * choices.length)] || prev;
        });
        scheduleNext();
      }, delay);
    };
    scheduleNext();
    return () => clearTimeout(timer);
  }, []);

  // 一次性"反应"心情（保存/同步成功后短暂开心一下，见 flashReaction）。
  // 用 ref 存 timer 而不是让每次调用都读闭包里的旧 timer，避免连续两次
  // 触发时 setTimeout 之间互相踩掉导致提前收回或收不回。
  const [reactionKey, setReactionKey] = React.useState(null);
  const reactionTimerRef = React.useRef(null);
  const flashReaction = React.useCallback((key) => {
    if (reactionTimerRef.current) clearTimeout(reactionTimerRef.current);
    setReactionKey(key);
    reactionTimerRef.current = setTimeout(() => {
      setReactionKey(null);
      reactionTimerRef.current = null;
    }, REACTION_FLASH_MS);
  }, []);
  React.useEffect(() => () => {
    if (reactionTimerRef.current) clearTimeout(reactionTimerRef.current);
  }, []);

  React.useEffect(() => {
    if (typeof document === 'undefined') return () => {};
    const sync = () => {
      const v = document.documentElement.dataset.memorypetsGate;
      setGateOpen(v === 'open');
    };
    sync();
    const obs = new MutationObserver(sync);
    obs.observe(document.documentElement, { attributes: true, attributeFilter: ['data-memorypets-gate'] });
    return () => obs.disconnect();
  }, []);

  // Re-fetch entries/categories from the host. This is the ONLY way the
  // panel learns about writes that did NOT go through its own fetch()
  // calls — most notably memorypets_upsert / memorypets_remove_entry being
  // called directly by the LLM (via the host service, not the REST API).
  // Without an explicit refresh path, a note the model just saved stays
  // invisible until the next unrelated setEntries() call (e.g. the user
  // adding a different entry) happens to overwrite the stale array.
  //
  // BUG FIX: check /status before /entries on every poll. Repro: `dsh web`
  // gets restarted (or the vault gets locked from another tab) while this
  // tab stays open without a full page reload — this React tree's
  // `unlocked` state keeps believing "unlocked" from before the restart,
  // so the panels stay reachable, but the host is genuinely locked again
  // and listEntries()/listCategories() silently return `[]` for a locked
  // vault (no error) — the panels render "unlocked" but empty. Locking and
  // re-entering the password "fixes" it only because handleUnlock() sets
  // fresh state from a real unlock response. Polling /status here keeps
  // the client's `unlocked`/`expanded` in sync with the host's actual
  // session state instead of trusting stale local state indefinitely.
  const refreshEntries = React.useCallback(() => {
    fetch('/memorypets-api/status')
      .then((r) => r.json())
      .then((s) => {
        if (!s.isUnlocked) {
          setUnlocked(false);
          setExpanded(false);
          setEntries([]);
          setCategories([]);
          return null;
        }
        return fetch('/memorypets-api/entries').then((r) => r.json());
      })
      .then((data) => {
        if (!data) return;
        if (Array.isArray(data.entries)) setEntries(data.entries);
        if (Array.isArray(data.categories)) setCategories(data.categories);
      })
      .catch(() => {});
  }, []);

  React.useEffect(() => {
    fetch('/memorypets-api/status')
      .then((r) => r.json())
      .then((data) => {
        setHasEnvelope(!!data.hasEnvelope);
        setUnlocked(!!data.isUnlocked);
      })
      .catch(() => {});
    fetch('/memorypets-api/codeword')
      .then((r) => r.json())
      .then((data) => { if (Array.isArray(data.codeWords)) setCodeWords(data.codeWords); })
      .catch(() => {});
    refreshEntries();
    fetch('/memorypets-api/settings')
      .then((r) => r.json())
      .then((data) => {
        if (typeof data.encryptionEnabled === 'boolean') setEncryptionEnabled(data.encryptionEnabled);
        if (typeof data.codewordGateEnabled === 'boolean') setCodewordGateEnabled(data.codewordGateEnabled);
      })
      .catch(() => {});
    fetch('/memorypets-api/cloud/status')
      .then((r) => r.json())
      .then((data) => { if (data.ok) setCloudStatus(data); })
      .catch(() => {});
  }, []);

  // Keep the panel in sync with LLM-driven writes while unlocked:
  //   1. Poll on a short interval — catches saves made while the panel is
  //      open (narrow or expanded) without the user touching anything.
  //   2. Re-fetch on tab focus / visibility regain — catches saves made
  //      while the tab was backgrounded, without waiting for the next
  //      poll tick.
  React.useEffect(() => {
    if (!unlocked) return () => {};
    const interval = setInterval(refreshEntries, 4000);
    const onFocus = () => refreshEntries();
    const onVisible = () => { if (document.visibilityState === 'visible') refreshEntries(); };
    window.addEventListener('focus', onFocus);
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      clearInterval(interval);
      window.removeEventListener('focus', onFocus);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, [unlocked, refreshEntries]);

  const handleSetup = () => {
    setError(null);
    if (!password || password.length < 6) { setError('主密码至少需要6个字符'); return; }
    const list = setupCodeWord.split(/[,，\s]+/).map((s) => s.trim()).filter(Boolean);
    fetch('/memorypets-api/setup', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ password, codeWords: list }),
    })
      .then((r) => r.json())
      .then((data) => {
        if (!data.ok) throw new Error(data.error || '保险柜创建失败');
        setUnlocked(true);
        setHasEnvelope(true);
        setPassword('');
        setSetupCodeWord('');
        if (Array.isArray(data.codeWords)) setCodeWords(data.codeWords);
        setEntries(data.entries || []);
        setCategories(Array.isArray(data.categories) ? data.categories : []);
      })
      .catch((e) => setError(e.message));
  };

  const handleUnlock = () => {
    setError(null);
    if (!password) { setError('请输入主密码'); return; }
    fetch('/memorypets-api/unlock', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ password }),
    })
      .then((r) => (r.ok ? r.json() : r.json().then((d) => { throw new Error(d.error || '解锁失败'); })))
      .then((data) => {
        setUnlocked(true);
        setPassword('');
        setEntries(data.entries || []);
        setCategories(Array.isArray(data.categories) ? data.categories : []);
      })
      .catch((e) => setError(e.message));
  };

  const handleSaveCodeWord = () => {
    setError(null);
    const list = editCodeWord.split(/[,，\s]+/).map((s) => s.trim()).filter(Boolean);
    fetch('/memorypets-api/codeword', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ codeWords: list }),
    })
      .then((r) => (r.ok ? r.json() : r.json().then((d) => { throw new Error(d.error || '保存失败'); })))
      .then((data) => {
        if (Array.isArray(data.codeWords)) setCodeWords(data.codeWords);
        setEditCodeWord('');
        setShowEditCodeWords(false);
      })
      .catch((e) => setError(e.message));
  };

  const handleChangePassword = () => {
    setError(null);
    if (!currentPwd) { setError('请输入当前主密码'); return; }
    if (!newPwd || newPwd.length < 6) { setError('新主密码至少需要6个字符'); return; }
    if (newPwd !== confirmPwd) { setError('两次输入的新密码不一致'); return; }
    fetch('/memorypets-api/change-password', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ currentPassword: currentPwd, newPassword: newPwd }),
    })
      .then((r) => (r.ok ? r.json() : r.json().then((d) => { throw new Error(d.error || '密码修改失败'); })))
      .then(() => {
        setCurrentPwd('');
        setNewPwd('');
        setConfirmPwd('');
        setShowChangePassword(false);
        setError('主密码已更新');
      })
      .catch((e) => setError(e.message));
  };

  const handleLock = () => {
    fetch('/memorypets-api/lock', { method: 'POST' })
      .then(() => {
        setUnlocked(false);
        setEntries([]);
        setExpanded(false);
        setEditingId(null);
        setSidebarFormMode('collapsed');
        setViewingId(null);
      })
      .catch(() => {});
  };

  const handleToggleCodewordGate = () => {
    setError(null);
    const next = !codewordGateEnabled;
    fetch('/memorypets-api/settings', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ codewordGateEnabled: next }),
    })
      .then((r) => (r.ok ? r.json() : r.json().then((d) => { throw new Error(d.error || '设置更新失败'); })))
      .then((data) => {
        if (typeof data.codewordGateEnabled === 'boolean') setCodewordGateEnabled(data.codewordGateEnabled);
      })
      .catch((e) => setError(e.message || '设置更新失败'));
  };

  const handleDisableEncryption = () => {
    setError(null);
    fetch('/memorypets-api/settings', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ encryptionEnabled: false }),
    })
      .then((r) => (r.ok ? r.json() : r.json().then((d) => { throw new Error(d.error || '设置更新失败'); })))
      .then((data) => {
        if (typeof data.encryptionEnabled === 'boolean') setEncryptionEnabled(data.encryptionEnabled);
      })
      .catch((e) => setError(e.message || '设置更新失败'));
  };

  const handleEnableEncryption = () => {
    setError(null);
    if (!enableEncPwd || enableEncPwd.length < 6) { setError('主密码至少需要6个字符'); return; }
    if (enableEncPwd !== enableEncPwd2) { setError('两次输入的主密码不一致'); return; }
    fetch('/memorypets-api/settings', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ encryptionEnabled: true, password: enableEncPwd }),
    })
      .then((r) => (r.ok ? r.json() : r.json().then((d) => { throw new Error(d.error || '设置更新失败'); })))
      .then((data) => {
        if (typeof data.encryptionEnabled === 'boolean') setEncryptionEnabled(data.encryptionEnabled);
        setEnableEncPwd('');
        setEnableEncPwd2('');
        setShowEnableEncryption(false);
      })
      .catch((e) => setError(e.message || '设置更新失败'));
  };

  const handleExport = () => {
    setError(null);
    fetch('/memorypets-api/export')
      .then((r) => (r.ok ? r.blob() : r.json().then((d) => { throw new Error(d.error || '导出失败'); })))
      .then((blob) => {
        const url = URL.createObjectURL(blob);
        const a = document.createElement('a');
        a.href = url;
        a.download = `memorypets-export-${new Date().toISOString().slice(0, 10)}.md`;
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        URL.revokeObjectURL(url);
      })
      .catch((e) => setError(e.message || '导出失败'));
  };

  const handleCloudRegister = () => {
    setCloudMessage(null);
    if (!cloudServerUrl || !cloudUsername || !cloudPassword) { setCloudMessage('请填写服务器地址、账号和密码'); return; }
    fetch('/memorypets-api/cloud/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ serverUrl: cloudServerUrl, username: cloudUsername, password: cloudPassword }),
    })
      .then((r) => r.json())
      .then((data) => {
        if (!data.ok) throw new Error(data.error || '注册失败');
        setCloudStatus({ ok: true, loggedIn: true, username: cloudUsername, serverUrl: cloudServerUrl });
        setCloudPassword('');
        setCloudMessage('注册成功，已登录。');
      })
      .catch((e) => setCloudMessage(e.message || '注册失败'));
  };

  const handleCloudLogin = () => {
    setCloudMessage(null);
    if (!cloudServerUrl || !cloudUsername || !cloudPassword) { setCloudMessage('请填写服务器地址、账号和密码'); return; }
    fetch('/memorypets-api/cloud/login', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ serverUrl: cloudServerUrl, username: cloudUsername, password: cloudPassword }),
    })
      .then((r) => r.json())
      .then((data) => {
        if (!data.ok) throw new Error(data.error || '登录失败');
        setCloudStatus({ ok: true, loggedIn: true, username: cloudUsername, serverUrl: cloudServerUrl });
        setCloudPassword('');
        setCloudMessage('登录成功。');
      })
      .catch((e) => setCloudMessage(e.message || '登录失败'));
  };

  const handleCloudLogout = () => {
    setCloudMessage(null);
    fetch('/memorypets-api/cloud/logout', { method: 'POST' })
      .then(() => {
        setCloudStatus({ loggedIn: false });
        setCloudMessage('已退出云同步账号。');
      })
      .catch(() => {});
  };

  const handleCloudSync = () => {
    setCloudMessage(null);
    if (cloudSyncing) return;
    setCloudSyncing(true);
    fetch('/memorypets-api/cloud/sync', { method: 'POST' })
      .then((r) => r.json())
      .then((data) => {
        if (!data.ok) throw new Error(data.error || '同步失败');
        if (Array.isArray(data.entries)) setEntries(data.entries);
        if (Array.isArray(data.categories)) setCategories(data.categories);
        const messages = {
          pushed: '已上传到云端。',
          // "merged" replaces the old "pulled" (整体覆盖) behavior: on a
          // version conflict we now merge entry-by-entry with the remote
          // copy instead of discarding local changes — see cloudSyncNow()
          // in packages/host/lib/index.mjs.
          merged: data.uploaded === false
            ? '本地与云端已合并，但重新上传暂时失败，请稍后再次点击"立即同步"。'
            : '已与云端合并（双方新增/修改都保留，不会互相覆盖）。',
        };
        setCloudMessage(messages[data.action] || '同步完成。');
        flashReaction('reminderSet');
      })
      .catch((e) => setCloudMessage(e.message || '同步失败'))
      .finally(() => setCloudSyncing(false));
  };

  // 定时自动同步。ref 而不是直接把 handleCloudSync 传给 setInterval，是
  // 因为 handleCloudSync 每次渲染都是新的函数（闭包捕获了当次的
  // cloudSyncing/cloudStatus），直接传会让 interval 里永远用着首次挂载
  // 那一刻的旧闭包，看不到之后的登录状态变化。ref 保证 interval 触发时
  // 总是调用"最新一次渲染"生成的那个版本。
  const handleCloudSyncRef = React.useRef(handleCloudSync);
  handleCloudSyncRef.current = handleCloudSync;

  React.useEffect(() => {
    try {
      localStorage.setItem('memorypets.autoSync.enabled', autoSyncEnabled ? '1' : '0');
      localStorage.setItem('memorypets.autoSync.minutes', String(autoSyncMinutes));
    } catch { /* localStorage 不可用（隐私模式等）就静默放弃持久化 */ }
  }, [autoSyncEnabled, autoSyncMinutes]);

  React.useEffect(() => {
    if (!autoSyncEnabled || !unlocked || !cloudStatus.loggedIn) return () => {};
    const ms = Math.max(1, Number(autoSyncMinutes) || 15) * 60 * 1000;
    const timer = setInterval(() => handleCloudSyncRef.current(), ms);
    return () => clearInterval(timer);
  }, [autoSyncEnabled, autoSyncMinutes, unlocked, cloudStatus.loggedIn]);

  const handleAddCategory = () => {
    setError(null);
    const name = newCategoryName.trim();
    if (!name) return;
    fetch('/memorypets-api/categories', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name }),
    })
      .then((r) => r.json().then((d) => ({ status: r.status, data: d })))
      .then(({ data }) => {
        if (!data.ok) throw new Error(data.error || '添加类目失败');
        setCategories(data.categories || []);
        setNewCategoryName('');
      })
      .catch((e) => setError(e.message || '添加类目失败'));
  };

  const handleRemoveCategory = (name) => {
    setError(null);
    fetch('/memorypets-api/categories/remove', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name }),
    })
      .then((r) => r.json().then((d) => ({ status: r.status, data: d })))
      .then(({ data }) => {
        if (!data.ok) throw new Error(data.error || '删除类目失败');
        setCategories(data.categories || []);
        if (selectedCategory === name) setSelectedCategory(null);
      })
      .catch((e) => setError(e.message || '删除类目失败'));
  };

  // Resets the shared add/edit form fields back to empty.
  const resetForm = () => {
    setFormLabel('');
    setFormValue('');
    setFormTags('');
    setFormDueDate('');
  };

  // "＋ 添加条目": opens the collapsed sidebar section in "quick" mode —
  // title only. Submitting it creates a bare note with empty content, then
  // handleAdd() immediately switches into "edit" mode for that same entry
  // so the user can type the content by hand (per request: 只有标题，点击
  // 添加后手动输入内容).
  const openQuickAdd = () => {
    setError(null);
    setEditingId(null);
    setFormKind('note');
    resetForm();
    setSidebarFormMode('quick');
  };

  // Clicking an existing entry (sidebar title list or the main list) opens
  // it for editing in the same shared form.
  const openEditEntry = (entry) => {
    setError(null);
    setEditingId(entry.id);
    // 编辑表单现在渲染在右侧详情区里（见下方 isEditingViewed），所以同时
    // 把 viewingId 对齐过去，保证右侧显示的正是这一条的编辑表单。
    setViewingId(entry.id);
    setFormKind(entry.kind === 'profile' || entry.kind === 'work' ? 'note' : entry.kind);
    setFormLabel(entry.label);
    // Credential values are never sent to the client (server always
    // projects them to '<HIDDEN>') — leaving this blank means "keep the
    // current secret unchanged" (see opUpsert's value-omitted semantics).
    setFormValue(entry.kind === 'credential' ? '' : (entry.value || ''));
    setFormTags(Array.isArray(entry.tags) ? entry.tags.join(', ') : '');
    setFormDueDate(entry.dueDate || '');
    setSidebarFormMode('edit');
  };

  const cancelForm = () => {
    setEditingId(null);
    resetForm();
    setSidebarFormMode('collapsed');
  };

  // Also used to fully reset the sidebar add/edit state when the notebook
  // overlay closes or the vault locks, so a half-filled edit never lingers
  // across sessions.
  const closeNotebook = () => {
    setExpanded(false);
    cancelForm();
  };

  const handleAdd = () => {
    setError(null);
    if (!formLabel.trim()) { setError('请填写标题'); return; }
    if (adding) return;
    setAdding(true);
    const tags = formTags.split(/[,，\s]+/).map((s) => s.trim()).filter(Boolean);
    const isQuickCreate = sidebarFormMode === 'quick';
    fetch('/memorypets-api/upsert', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        ...(editingId ? { id: editingId } : {}),
        kind: isQuickCreate ? 'note' : formKind,
        label: formLabel,
        // Quick-create only asks for a title — content stays unset (kept
        // empty for a new entry, or left as-is for an edit) until the user
        // fills it in manually in the edit form that follows.
        ...(isQuickCreate ? {} : { value: formValue }),
        ...(tags.length ? { tags } : {}),
        ...(formDueDate ? { dueDate: formDueDate } : {}),
      }),
    })
      .then((r) => r.json().then((d) => ({ status: r.status, data: d })))
      .then(({ status, data }) => {
        if (!data.ok) throw new Error(data.error || '保存失败');
        if (Array.isArray(data.entries)) setEntries(data.entries);
        if (Array.isArray(data.categories)) setCategories(data.categories);
        if (isQuickCreate && data.id) {
          setEditingId(data.id);
          setViewingId(data.id);
          setSidebarFormMode('edit');
          setFormValue('');
        } else {
          cancelForm();
          // 只在"完整保存"（非快速创建的中间态）之后才闪一下开心反应——
          // 快速创建后紧接着还要手动填内容，那一步还没真的"记完"。
          flashReaction('notified');
        }
      })
      .catch((e) => setError(e.message || '保存失败'))
      .finally(() => setAdding(false));
  };

  // Performs the actual delete call. Callers should route through
  // `pendingDelete` (see requestRemove/confirmRemove below) rather than
  // calling this directly, so the user always sees a confirmation dialog
  // first — a deleted entry cannot be recovered.
  const handleRemove = (id) => {
    setError(null);
    fetch('/memorypets-api/remove', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ id }),
    })
      .then((r) => r.json().then((d) => ({ status: r.status, data: d })))
      .then(({ status, data }) => {
        if (!data.ok) throw new Error(data.error || '删除失败');
        if (Array.isArray(data.entries)) setEntries(data.entries);
        if (Array.isArray(data.categories)) setCategories(data.categories);
        setViewingId((cur) => (cur === id ? null : cur));
      })
      .catch((e) => setError(e.message || '删除失败'));
  };

  // Delete-button handler: opens the confirmation dialog instead of
  // deleting immediately.
  const requestRemove = (entry) => setPendingDelete(entry);

  const confirmRemove = () => {
    if (!pendingDelete) return;
    handleRemove(pendingDelete.id);
    setPendingDelete(null);
  };

  const wrapperStyle = {
    position: 'fixed',
    right: 24,
    bottom: 24,
    zIndex: 9999,
    display: 'flex',
    flexDirection: 'column',
    alignItems: 'flex-end',
    gap: 8,
    fontFamily:
      "-apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif",
    pointerEvents: 'none',
  };

  const petStyle = {
    width: 120,
    height: 120,
    objectFit: 'contain',
    userSelect: 'none',
    pointerEvents: 'auto',
    cursor: 'pointer',
    filter: gateOpen
      ? 'drop-shadow(0 0 18px rgba(255, 196, 80, 0.95)) drop-shadow(0 4px 12px rgba(0,0,0,0.18))'
      : 'drop-shadow(0 4px 12px rgba(0,0,0,0.18))',
    transition: 'filter 200ms ease-out, transform 150ms ease-out',
  };
  // Drive the pet sprite from the gate state: when the user types a code-
  // word into the dsh composer the pet switches to "thinking" and glows so
  // the UI surfaces the activation. When the user submits, the pet returns
  // to "waiting" automatically (next state change wins).
  //
  // Priority (highest first) — each of these overrides the idle random
  // mood while it applies, then falls back to the next one down:
  //   1. gateOpen      — 用户正在输入暗语（最高优先级，跟原来一样）
  //   2. reactionKey   — 保存/同步成功的一次性反应（flashReaction 触发）
  //   3. cloudSyncing  — 云同步进行中
  //   4. adding        — 正在保存条目
  //   5. viewingId 且未在编辑 —— 正在查看一条已有条目详情
  //   6. stateKey      — 闲置随机心情
  const effectiveState = gateOpen
    ? 'thinking'
    : reactionKey
    ? reactionKey
    : cloudSyncing
    ? 'checking'
    : adding
    ? 'noting'
    : (viewingId && sidebarFormMode !== 'edit')
    ? 'reading'
    : stateKey;
  const finalImgSrc = useAnimationFrame(effectiveState) || imgSrc;

  const panelStyle = {
    pointerEvents: 'auto',
    width: 320,
    maxHeight: '70vh',
    overflow: 'auto',
    background: 'rgba(255,255,255,0.97)',
    border: '1px solid rgba(0,0,0,0.08)',
    borderRadius: 14,
    boxShadow: '0 12px 32px rgba(0,0,0,0.14)',
    padding: 14,
    color: '#1f2937',
    fontSize: 13,
    lineHeight: 1.5,
  };

  const chipIdle = {
    padding: '4px 10px',
    borderRadius: 999,
    border: '1px solid rgba(0,0,0,0.12)',
    background: '#fff',
    color: '#374151',
    fontSize: 12,
    cursor: 'pointer',
  };

  const inputStyle = {
    width: '100%',
    boxSizing: 'border-box',
    padding: '6px 8px',
    borderRadius: 8,
    border: '1px solid rgba(0,0,0,0.15)',
    fontSize: 13,
    outline: 'none',
    marginBottom: 8,
  };

  const btnStyle = {
    padding: '6px 12px',
    borderRadius: 8,
    border: '1px solid #6366f1',
    background: '#6366f1',
    color: '#fff',
    fontSize: 12,
    cursor: 'pointer',
  };

  const btnGhost = {
    padding: '4px 8px',
    borderRadius: 6,
    border: '1px solid rgba(0,0,0,0.12)',
    background: '#fff',
    color: '#6b7280',
    fontSize: 11,
    cursor: 'pointer',
  };

  // `wrap: true` (used by the expanded full-screen notebook, which has room
  // to spare) shows the full value instead of clipping it to one line —
  // the narrow floating panel keeps the old single-line ellipsis behavior.
  const entryRow = (e, { wrap = false } = {}) =>
    h(
      'div',
      {
        key: e.id,
        style: {
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '6px 8px',
          borderRadius: 8,
          background: 'rgba(99,102,241,0.06)',
          marginBottom: 6,
          gap: 8,
      },
    },
    h(
      'div',
      { style: { minWidth: 0, flex: 1, cursor: 'pointer' }, onClick: () => openEditEntry(e), title: '点击编辑' },
      h('div', { style: { fontSize: 12, color: '#6b7280' } }, `[${kindNames[e.kind] || e.kind}] ${e.label}`),
      h(
        'div',
        {
          style: wrap
            ? { fontSize: 13, color: '#111827', whiteSpace: 'pre-wrap', wordBreak: 'break-word' }
            : { fontSize: 13, color: '#111827', overflow: 'hidden', textOverflow: 'ellipsis' },
        },
        e.kind === 'credential' ? (e.hint ?? '••••••••') : e.value,
      ),
      (Array.isArray(e.tags) && e.tags.length) || e.dueDate
        ? h(
            'div',
            { style: { fontSize: 11, color: '#9ca3af', marginTop: 2 } },
            [
              Array.isArray(e.tags) && e.tags.length ? '🏷️ ' + e.tags.join(', ') : null,
              e.dueDate ? '⏰ ' + e.dueDate : null,
            ].filter(Boolean).join('  '),
          )
        : null,
    ),
    h(
      'div',
      { style: { display: 'flex', gap: 4, flexShrink: 0 } },
      // 折叠按钮只在窄面板（默认折叠列表，见下面 collapsedRow）里需要——
      // 全屏笔记本走另一套左侧标题列表 + 右侧详情区，不会调这个分支。
      h('button', { style: btnGhost, onClick: () => toggleExpanded(e.id), title: '收起' }, '▾'),
      h('button', { style: btnGhost, onClick: () => requestRemove(e) }, '删除'),
    ),
  );

  // 云同步"账号设置"折叠内容——登录/注册表单，或已登录时的账号信息 +
  // 定时自动同步开关 + 退出账号。抽成函数是因为窄面板和展开笔记本的顶栏
  // 都要能打开同一份设置（宽面板本来只有"立即同步"没有这个，是 bug：
  // 宽面板理应功能不少于窄面板）。
  const renderCloudSyncSettings = () =>
    h(
      'div',
      { style: { borderRadius: 8, background: 'rgba(0,0,0,0.02)', padding: 8, marginBottom: 8 } },
      h('div', { style: { color: '#6b7280', fontSize: 11, marginBottom: 6 } },
        '云端只存储加密后的密文，绝不接触主密码或明文内容。云账号密码与主密码是两个独立的密钥，可用于在手机 App 上登录同一账号做多端同步。'),
      cloudStatus.loggedIn
        ? h(React.Fragment, null,
            h('div', { style: { fontSize: 12, color: '#111827', marginBottom: 6 } },
              `已登录：${cloudStatus.username || ''} @ ${cloudStatus.serverUrl || ''}`),
            h('label', { style: { display: 'flex', alignItems: 'center', gap: 6, fontSize: 12, marginBottom: 6, cursor: 'pointer' } },
              h('input', {
                type: 'checkbox',
                checked: autoSyncEnabled,
                onChange: (ev) => setAutoSyncEnabled(ev.target.checked),
              }),
              '定时自动同步，每',
              h('select', {
                style: { padding: '2px 4px', borderRadius: 4, border: '1px solid rgba(0,0,0,0.15)' },
                value: autoSyncMinutes,
                disabled: !autoSyncEnabled,
                onChange: (ev) => setAutoSyncMinutes(Number(ev.target.value)),
                onClick: (ev) => ev.stopPropagation(),
              },
                [5, 15, 30, 60].map((m) => h('option', { key: m, value: m }, m)),
              ),
              '分钟',
            ),
            h('div', { style: { display: 'flex', gap: 6, flexWrap: 'wrap' } },
              h('button', { style: btnGhost, onClick: handleCloudLogout }, '退出云账号'),
            ),
          )
        : h(React.Fragment, null,
            h('input', {
              style: inputStyle,
              placeholder: '同步服务器地址，例如 https://sync.example.com',
              value: cloudServerUrl,
              onChange: (ev) => setCloudServerUrl(ev.target.value),
            }),
            h('input', {
              style: inputStyle,
              placeholder: '云账号（3-64位字母/数字/._@-）',
              value: cloudUsername,
              onChange: (ev) => setCloudUsername(ev.target.value),
            }),
            h('input', {
              style: inputStyle,
              type: 'password',
              placeholder: '云账号密码（至少8个字符，与主密码不同）',
              value: cloudPassword,
              onChange: (ev) => setCloudPassword(ev.target.value),
            }),
            h('div', { style: { display: 'flex', gap: 6 } },
              h('button', { style: btnStyle, onClick: handleCloudLogin }, '登录'),
              h('button', { style: btnGhost, onClick: handleCloudRegister }, '注册新账号'),
            ),
          ),
      cloudMessage && h('div', { style: { fontSize: 11, color: '#6b7280', marginTop: 6 } }, cloudMessage),
    );

  // 窄面板条目列表默认态：只显示标题，点标题展开成上面的 entryRow 全文
  // （用户原话："我对哪个感兴趣我来手动展开"）。删除按钮直接留在折叠行上，
  // 不用先展开才能删。
  const collapsedRow = (e) =>
    h(
      'div',
      {
        key: e.id,
        style: {
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '5px 8px',
          borderRadius: 8,
          background: 'rgba(99,102,241,0.06)',
          marginBottom: 6,
          gap: 8,
        },
      },
      h(
        'div',
        {
          style: { minWidth: 0, flex: 1, display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer', overflow: 'hidden' },
          onClick: () => toggleExpanded(e.id),
          title: '点击展开',
        },
        h('span', { style: { fontSize: 10, color: '#9ca3af', flexShrink: 0 } }, '▸'),
        h(
          'span',
          { style: { fontSize: 12, color: '#111827', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' } },
          `${e.kind === 'credential' ? '🔒' : '📝'} ${e.label}`,
        ),
      ),
      h('button', { style: btnGhost, onClick: () => requestRemove(e) }, '删除'),
    );

  // Entries visible in the expanded notebook: filtered by the selected
  // category (matches entry.tags, case-insensitively) and by the free-text
  // search box (matches label or value).
  //
  // The right-hand detail pane only ever shows ONE of these at a time
  // (see `viewingEntry` below) — never a stacked summary of all of them.
  const notebookEntries = entries.filter((e) => {
    if (selectedCategory) {
      const tags = Array.isArray(e.tags) ? e.tags.map((t) => t.toLowerCase()) : [];
      if (!tags.includes(selectedCategory.toLowerCase())) return false;
    }
    if (notebookSearch.trim()) {
      const q = notebookSearch.trim().toLowerCase();
      const hay = (e.label + ' ' + (e.kind === 'credential' ? '' : e.value)).toLowerCase();
      if (!hay.includes(q)) return false;
    }
    return true;
  });

  // 右侧详情区当前应该展示的那一条：优先用户显式点选的 viewingId；如果它
  // 已经被删除或被当前筛选条件排除掉了，就退回到筛选结果里的第一条；筛选
  // 结果为空则是 null（此时详情区显示空态提示）。
  const viewingEntry =
    notebookEntries.find((e) => e.id === viewingId) || notebookEntries[0] || null;

  // 右侧详情区是否应该渲染"编辑表单"而不是只读的 Markdown 详情：
  // 必须同时满足"侧边栏处于 edit 态"和"正在编辑的就是当前查看的这一条"
  // ——避免编辑到一半切去查看别的条目时，右侧显示错行。
  const isEditingViewed =
    sidebarFormMode === 'edit' && !!editingId && !!viewingEntry && editingId === viewingEntry.id;

  // Shared "添加/编辑条目" form body — used by the narrow floating panel
  // (always full fields) and the expanded full-screen notebook's sidebar
  // (which can render it in three flavors):
  //   quick=true              — only a title input (＋ 添加条目 flow)
  //   quick=false, editingId  — full fields, editing an existing entry
  //   quick=false, no id      — full fields, plain create (narrow panel)
  const renderAddEntryForm = ({ quick = false, large = false } = {}) =>
    h(
      React.Fragment,
      null,
      !quick &&
        h(
          'select',
          { style: inputStyle, value: formKind, onChange: (ev) => setFormKind(ev.target.value) },
          h('option', { value: 'note' }, '笔记'),
          h('option', { value: 'credential' }, '凭证'),
        ),
      h('input', {
        style: inputStyle,
        placeholder: quick ? '标题，例如：Knox Studio 发布记录' : '标题（例如：工作邮箱）',
        value: formLabel,
        onChange: (ev) => setFormLabel(ev.target.value),
        autoFocus: quick,
        onKeyDown: (ev) => { if (quick && ev.key === 'Enter') handleAdd(); },
      }),
      // 内容字段：凭证是单行密文，用 <input type=password>；笔记则是多行
      // <textarea>（之前这里统一用单行 <input>，多行笔记完全没法好好编辑）。
      !quick &&
        (formKind === 'credential'
          ? h('input', {
              style: inputStyle,
              placeholder: editingId ? '内容（留空 = 不修改原密文）' : '内容',
              value: formValue,
              onChange: (ev) => setFormValue(ev.target.value),
              type: 'password',
            })
          : h('textarea', {
              style: {
                ...inputStyle,
                minHeight: large ? 320 : 90,
                resize: 'vertical',
                fontFamily: 'inherit',
                lineHeight: 1.5,
              },
              placeholder: '内容（支持 Markdown：**粗体**、# 标题、- 列表、```代码块``` 等）',
              value: formValue,
              onChange: (ev) => setFormValue(ev.target.value),
            })),
      // Tags/categories: visible for every kind (previously note-only, which
      // is why they were easy to miss) — clicking a category chip appends
      // it to the tag list; typing a brand-new tag auto-registers it as a
      // new category once saved (handled host-side in Vault#upsert).
      !quick &&
        h('div', { style: { display: 'flex', gap: 4, flexWrap: 'wrap', marginBottom: 6 } },
          categories.map((c) =>
            h(
              'button',
              {
                key: c,
                type: 'button',
                style: { ...chipIdle, padding: '2px 8px', fontSize: 11 },
                onClick: () => {
                  const list = formTags.split(/[,，\s]+/).map((s) => s.trim()).filter(Boolean);
                  if (!list.some((t) => t.toLowerCase() === c.toLowerCase())) {
                    setFormTags([...list, c].join(', '));
                  }
                },
              },
              c,
            ),
          ),
        ),
      !quick &&
        h('input', {
          style: inputStyle,
          placeholder: '类目/标签，用逗号分隔（例如：工作, 计划）',
          value: formTags,
          onChange: (ev) => setFormTags(ev.target.value),
        }),
      !quick && formKind === 'note' &&
        h('input', {
          style: inputStyle,
          type: 'date',
          placeholder: '截止日期（可选）',
          value: formDueDate,
          onChange: (ev) => setFormDueDate(ev.target.value),
        }),
      h(
        'div',
        { style: { display: 'flex', gap: 6 } },
        h(
          'button',
          {
            style: { ...btnStyle, opacity: adding ? 0.6 : 1, cursor: adding ? 'wait' : 'pointer', flex: 1 },
            onClick: handleAdd,
            disabled: adding,
          },
          adding ? '保存中…' : quick ? '创建' : editingId ? '保存' : '添加',
        ),
        (quick || editingId) &&
          h('button', { style: btnGhost, onClick: cancelForm, disabled: adding }, '取消'),
      ),
    );

return h(
  'div',
  { style: wrapperStyle },
  showPanel &&
    h(
      'div',
      { style: panelStyle },
      h('div', { style: { fontWeight: 600, marginBottom: 10, fontSize: 14 } }, '记忆宠物'),
      error
        ? h('div', {
            style: {
              padding: '6px 8px',
              borderRadius: 8,
              background: '#fef2f2',
              color: '#b91c1c',
              fontSize: 12,
              marginBottom: 10,
            },
          }, error)
        : null,
      unlocked
        ? h(
            React.Fragment,
            null,
            h(
              'div',
              { style: { marginBottom: 10, display: 'flex', gap: 6, flexWrap: 'wrap' } },
              h(
                'button',
                { style: btnStyle, onClick: () => { refreshEntries(); setExpanded(true); } },
                '📓 展开笔记本',
              ),
              h(
                'button',
                { style: btnGhost, onClick: handleLock },
                '上锁',
              ),
              h(
                'div',
                { style: { fontSize: 12, color: '#6b7280', display: 'flex', alignItems: 'center', gap: 6 } },
                h('span', null, '暗语：'),
                codeWords.length
                  ? codeWords.map((w) => h('span', { key: w, style: { ...btnGhost, padding: '2px 6px' } }, w))
                  : h('span', null, '（默认）'),
              ),
            ),
            // ── 云同步：挪到最上面（原来放在"安全设置"最后一项，得滚到底才
            // 摸得到"立即同步"按钮）。常驻一行快捷同步按钮 + 一个"账号设置"
            // 折叠区（登录/注册表单、退出账号、定时自动同步开关）。
            h(
              'div',
              {
                style: {
                  display: 'flex', alignItems: 'center', justifyContent: 'space-between',
                  gap: 6, marginBottom: 8, padding: '6px 8px', borderRadius: 8,
                  background: 'rgba(99,102,241,0.06)', flexWrap: 'wrap',
                },
              },
              h(
                'div',
                { style: { fontSize: 12, color: '#374151', minWidth: 0, overflow: 'hidden', textOverflow: 'ellipsis' } },
                cloudStatus.loggedIn
                  ? `☁️ ${cloudStatus.username || ''}${autoSyncEnabled ? ` · 每${autoSyncMinutes}分钟自动同步` : ''}`
                  : '☁️ 未登录云同步',
              ),
              h(
                'div',
                { style: { display: 'flex', gap: 6, flexShrink: 0 } },
                cloudStatus.loggedIn &&
                  h('button', {
                    style: { ...btnStyle, opacity: cloudSyncing ? 0.6 : 1, cursor: cloudSyncing ? 'wait' : 'pointer' },
                    onClick: handleCloudSync,
                    disabled: cloudSyncing,
                  }, cloudSyncing ? '同步中…' : '立即同步'),
                h('button', { style: btnGhost, onClick: () => setShowCloudSync((v) => !v) }, showCloudSync ? '收起' : (cloudStatus.loggedIn ? '账号设置' : '登录/注册')),
              ),
            ),
            showCloudSync && renderCloudSyncSettings(),
            entries.length
              ? h('div', null, entries.map((e) => (expandedIds.includes(e.id) ? entryRow(e) : collapsedRow(e))))
              : h('div', { style: { color: '#6b7280', marginBottom: 10 } }, '还没有条目。窄面板放不下整本笔记，点上面的"展开笔记本"按分类浏览全部内容。'),
            h(
              'div',
              { style: { borderTop: '1px solid rgba(0,0,0,0.08)', paddingTop: 10, marginTop: 6 } },
              h('div', { style: { fontWeight: 600, marginBottom: 6, fontSize: 12 } }, editingId ? '编辑条目' : '添加条目'),
              renderAddEntryForm(),
            ),
            h(
              'div',
              { style: { borderTop: '1px solid rgba(0,0,0,0.08)', paddingTop: 10, marginTop: 10 } },
              h('div', { style: { fontWeight: 600, marginBottom: 6, fontSize: 12 } }, '安全设置'),
              h('div', { style: { display: 'flex', gap: 8, marginBottom: 8, flexWrap: 'wrap' } },
                h('button', { style: btnGhost, onClick: () => setShowEditCodeWords((v) => !v) }, '修改暗语'),
                h('button', { style: btnGhost, onClick: () => setShowChangePassword((v) => !v) }, '修改主密码'),
                h('button', { style: btnGhost, onClick: handleExport }, '导出为 Markdown'),
              ),
              showEditCodeWords &&
                h(React.Fragment, null,
                  h('div', { style: { color: '#6b7280', fontSize: 11, marginBottom: 6 } },
                    '暗语是您私有的"暗号"——多个暗语可用英文逗号、空格或中文逗号分隔。'
                    + ' 保存后会 REPLACE（覆盖）之前的全部暗语；旧的暗语立即失效。'),
                  h('input', {
                    style: inputStyle,
                    placeholder: '例如：小秘密， 芝麻开门',
                    value: editCodeWord,
                    onChange: (ev) => setEditCodeWord(ev.target.value),
                  }),
                  h('button', { style: btnStyle, onClick: handleSaveCodeWord }, '保存暗语'),
                ),
              showChangePassword &&
                h(React.Fragment, null,
                  h('input', {
                    style: inputStyle,
                    type: 'password',
                    placeholder: '当前主密码',
                    value: currentPwd,
                    onChange: (ev) => setCurrentPwd(ev.target.value),
                  }),
                  h('input', {
                    style: inputStyle,
                    type: 'password',
                    placeholder: '新主密码（至少6个字符）',
                    value: newPwd,
                    onChange: (ev) => setNewPwd(ev.target.value),
                  }),
                  h('input', {
                    style: inputStyle,
                    type: 'password',
                    placeholder: '确认新主密码',
                    value: confirmPwd,
                    onChange: (ev) => setConfirmPwd(ev.target.value),
                  }),
                  h('button', { style: btnStyle, onClick: handleChangePassword }, '更新主密码'),
                ),
              h(
                'div',
                { style: { borderTop: '1px solid rgba(0,0,0,0.06)', paddingTop: 8, marginTop: 8 } },
                h('label', { style: { display: 'flex', alignItems: 'center', gap: 6, fontSize: 12, marginBottom: 6, cursor: 'pointer' } },
                  h('input', {
                    type: 'checkbox',
                    checked: codewordGateEnabled,
                    onChange: handleToggleCodewordGate,
                  }),
                  '启用暗语门槛（关闭后，随时可以让我读写记忆，无需先说暗语）',
                ),
                h('div', { style: { display: 'flex', alignItems: 'center', gap: 6, fontSize: 12, flexWrap: 'wrap' } },
                  h('label', { style: { display: 'flex', alignItems: 'center', gap: 6, cursor: encryptionEnabled ? 'pointer' : 'default' } },
                    h('input', {
                      type: 'checkbox',
                      checked: encryptionEnabled,
                      onChange: () => {
                        if (encryptionEnabled) handleDisableEncryption();
                        else setShowEnableEncryption((v) => !v);
                      },
                    }),
                    '启用加密存储（关闭后条目以明文保存在本机，适合非私密的工作笔记/计划/家庭事务）',
                  ),
                ),
                showEnableEncryption && !encryptionEnabled &&
                  h(React.Fragment, null,
                    h('input', {
                      style: inputStyle,
                      type: 'password',
                      placeholder: '新主密码（至少6个字符）',
                      value: enableEncPwd,
                      onChange: (ev) => setEnableEncPwd(ev.target.value),
                    }),
                    h('input', {
                      style: inputStyle,
                      type: 'password',
                      placeholder: '确认新主密码',
                      value: enableEncPwd2,
                      onChange: (ev) => setEnableEncPwd2(ev.target.value),
                    }),
                    h('button', { style: btnStyle, onClick: handleEnableEncryption }, '启用加密'),
                  ),
              ),
            ),
          )
        : hasEnvelope
          ? h(
              React.Fragment,
              null,
              h(
                'div',
                { style: { color: '#6b7280', marginBottom: 10 } },
                '保险柜已上锁，请输入主密码解锁。',
              ),
              h('input', {
                style: inputStyle,
                type: 'password',
                placeholder: '主密码',
                value: password,
                onChange: (ev) => setPassword(ev.target.value),
                onKeyDown: (ev) => {
                  if (ev.key === 'Enter') handleUnlock();
                },
              }),
              h('button', { style: btnStyle, onClick: handleUnlock }, '解锁'),
            )
          : h(
              React.Fragment,
              null,
              h(
                'div',
                { style: { color: '#6b7280', marginBottom: 10 } },
                '欢迎使用！请设置主密码，并可选择设置自定义暗语。',
              ),
              h('input', {
                style: inputStyle,
                type: 'password',
                placeholder: '主密码（至少6个字符）',
                value: password,
                onChange: (ev) => setPassword(ev.target.value),
              }),
              h('input', {
                style: inputStyle,
                placeholder: '自定义暗语 — 例如：小秘密， 芝麻开门',
                value: setupCodeWord,
                onChange: (ev) => setSetupCodeWord(ev.target.value),
              }),
              h('button', { style: btnStyle, onClick: handleSetup }, '创建保险柜'),
              h(
                'div',
                { style: { color: '#9ca3af', fontSize: 11, marginTop: 8 } },
                '忘记主密码？请在 harness-plugin 目录下运行 `pnpm reset-vault` 清除本地加密文件并重新创建。',
              ),
            ),
      ),
    h('img', {
      style: petStyle,
      src: finalImgSrc,
      alt: '记忆宠物',
      onClick: () => setShowPanel((v) => !v),
      title: '点击打开记忆宠物面板',
    }),
    expanded && unlocked &&
      h(
        'div',
        {
          // Full-viewport backdrop. `position: fixed` here is relative to
          // the viewport (not to wrapperStyle's small bottom-right box), so
          // this covers the whole window regardless of where the pet sits.
          style: {
            position: 'fixed',
            inset: 0,
            background: 'rgba(15,23,42,0.45)',
            zIndex: 10000,
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            pointerEvents: 'auto',
          },
          onClick: closeNotebook,
        },
        h(
          'div',
          {
            style: isMaximized
              ? {
                  width: '98vw',
                  height: '96vh',
                  background: '#fff',
                  borderRadius: 16,
                  boxShadow: '0 24px 64px rgba(0,0,0,0.35)',
                  display: 'flex',
                  overflow: 'hidden',
                  color: '#1f2937',
                  fontSize: 13,
                }
              : {
                  width: 'min(1000px, 92vw)',
                  height: '86vh',
                  background: '#fff',
                  borderRadius: 16,
                  boxShadow: '0 24px 64px rgba(0,0,0,0.35)',
                  display: 'flex',
                  overflow: 'hidden',
                  color: '#1f2937',
                  fontSize: 13,
                },
            onClick: (ev) => ev.stopPropagation(),
          },
          // ── 左侧类目栏 ──────────────────────────────────────────
          h(
            'div',
            {
              style: {
                width: 280,
                flexShrink: 0,
                borderRight: '1px solid rgba(0,0,0,0.08)',
                background: '#f9fafb',
                padding: 14,
                overflowY: 'auto',
              },
            },
            h('div', { style: { fontWeight: 700, fontSize: 15, marginBottom: 12 } }, '📓 我的笔记本'),
            h(
              'div',
              {
                style: {
                  padding: '6px 10px',
                  borderRadius: 8,
                  marginBottom: 4,
                  cursor: 'pointer',
                  fontWeight: selectedCategory === null ? 700 : 400,
                  background: selectedCategory === null ? 'rgba(99,102,241,0.12)' : 'transparent',
                  color: selectedCategory === null ? '#4338ca' : '#374151',
                },
                onClick: () => setSelectedCategory(null),
              },
              `全部（${entries.length}）`,
            ),
            categories.map((c) => {
              const count = entries.filter((e) => Array.isArray(e.tags) && e.tags.some((t) => t.toLowerCase() === c.toLowerCase())).length;
              const active = selectedCategory === c;
              return h(
                'div',
                {
                  key: c,
                  style: {
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    padding: '6px 10px',
                    borderRadius: 8,
                    marginBottom: 4,
                    cursor: 'pointer',
                    fontWeight: active ? 700 : 400,
                    background: active ? 'rgba(99,102,241,0.12)' : 'transparent',
                    color: active ? '#4338ca' : '#374151',
                  },
                  onClick: () => setSelectedCategory(c),
                },
                h('span', null, `${c}（${count}）`),
                h(
                  'span',
                  {
                    title: '删除该类目（不会删除条目本身）',
                    style: { color: '#9ca3af', fontSize: 11, cursor: 'pointer' },
                    onClick: (ev) => { ev.stopPropagation(); handleRemoveCategory(c); },
                  },
                  '✕',
                ),
              );
            }),
            h(
              'div',
              { style: { marginTop: 10, borderTop: '1px solid rgba(0,0,0,0.08)', paddingTop: 10 } },
              h('input', {
                style: { ...inputStyle, marginBottom: 6 },
                placeholder: '新类目，例如：旅行',
                value: newCategoryName,
                onChange: (ev) => setNewCategoryName(ev.target.value),
                onKeyDown: (ev) => { if (ev.key === 'Enter') handleAddCategory(); },
              }),
              h('button', { style: { ...btnGhost, width: '100%' }, onClick: handleAddCategory }, '＋ 添加类目'),
            ),
            // 添加条目——放在"＋ 添加类目"下面。默认折叠成一个按钮，腾出的
            // 空间用来列出所有条目标题（点标题在右侧详情区查看/编辑）；点按钮
            // 后先只填标题，创建成功立刻转入编辑态——编辑表单渲染在右侧详情区
            // 里（见 isEditingViewed），这里的左侧列表在 'edit' 态下也照常显示，
            // 方便一边编辑一边切换到别的条目。
            h(
              'div',
              { style: { marginTop: 10, borderTop: '1px solid rgba(0,0,0,0.08)', paddingTop: 10 } },
              sidebarFormMode === 'quick'
                ? h(
                    React.Fragment,
                    null,
                    h('div', { style: { fontWeight: 600, marginBottom: 8, fontSize: 12 } }, '添加条目'),
                    renderAddEntryForm({ quick: true }),
                  )
                : h(
                    React.Fragment,
                    null,
                    h('button', { style: { ...btnStyle, width: '100%' }, onClick: openQuickAdd }, '＋ 添加条目'),
                    h(
                      'div',
                      { style: { marginTop: 10, fontWeight: 600, fontSize: 12, color: '#6b7280' } },
                      `所有条目（${notebookEntries.length}）`,
                    ),
                    notebookEntries.length
                      ? notebookEntries.map((e) => {
                          const active = viewingEntry && e.id === viewingEntry.id;
                          return h(
                            'div',
                            {
                              key: e.id,
                              title: e.label,
                              style: {
                                display: 'flex',
                                alignItems: 'center',
                                justifyContent: 'space-between',
                                gap: 4,
                                padding: '5px 6px',
                                borderRadius: 6,
                                fontSize: 12,
                                color: active ? '#4338ca' : '#374151',
                                background: active ? 'rgba(99,102,241,0.12)' : 'transparent',
                                fontWeight: active ? 600 : 400,
                                cursor: 'pointer',
                              },
                              // 点标题 = 在右侧详情区查看这一条（单条展示，
                              // 不是汇总列表）；编辑走旁边单独的 ✎ 按钮。
                              onClick: () => setViewingId(e.id),
                            },
                            h(
                              'span',
                              { style: { minWidth: 0, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', flex: 1 } },
                              `${e.kind === 'credential' ? '🔒' : '📝'} ${e.label}`,
                            ),
                            h(
                              'button',
                              {
                                style: { ...btnGhost, padding: '1px 6px', fontSize: 10, flexShrink: 0 },
                                title: '编辑',
                                onClick: (ev) => { ev.stopPropagation(); openEditEntry(e); },
                              },
                              '✎',
                            ),
                          );
                        })
                      : h('div', { style: { fontSize: 12, color: '#9ca3af', marginTop: 4 } }, '还没有条目'),
                  ),
            ),
          ),
          // ── 右侧内容区 ──────────────────────────────────────────
          h(
            'div',
            { style: { flex: 1, display: 'flex', flexDirection: 'column', minWidth: 0 } },
            h(
              'div',
              {
                style: {
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'space-between',
                  padding: '12px 16px',
                  borderBottom: '1px solid rgba(0,0,0,0.08)',
                },
              },
              h('input', {
                style: { ...inputStyle, marginBottom: 0, maxWidth: 320 },
                placeholder: '搜索标题或内容…',
                value: notebookSearch,
                onChange: (ev) => setNotebookSearch(ev.target.value),
              }),
              h(
                'div',
                { style: { display: 'flex', alignItems: 'center', gap: 8, flexShrink: 0 } },
                // 展开笔记本之前完全没有云同步入口——想同步就得先关掉这个
                // 全屏视图、回到窄面板去点。直接在这里也放一个，跟窄面板同
                // 一套按钮（立即同步 + 账号设置，登录/注册/自动同步全都能
                // 在这打开，宽面板不该比窄面板功能少）。
                cloudStatus.loggedIn &&
                  h('button', {
                    style: { ...btnGhost, opacity: cloudSyncing ? 0.6 : 1, cursor: cloudSyncing ? 'wait' : 'pointer' },
                    onClick: handleCloudSync,
                    disabled: cloudSyncing,
                    title: cloudMessage || '同步到云端',
                  }, cloudSyncing ? '☁️ 同步中…' : '☁️ 立即同步'),
                h('button', {
                  style: btnGhost,
                  onClick: () => setShowCloudSync((v) => !v),
                }, showCloudSync ? '收起云同步设置' : (cloudStatus.loggedIn ? '⚙️ 账号设置' : '☁️ 登录/注册')),
                h('button', {
                  style: btnGhost,
                  title: isMaximized ? '还原窗口大小' : '最大化窗口',
                  onClick: () => setIsMaximized((v) => !v),
                }, isMaximized ? '⤡ 还原' : '⤢ 最大化'),
                h('button', { style: btnGhost, onClick: closeNotebook }, '✕ 关闭'),
              ),
            ),
            showCloudSync &&
              h('div', { style: { padding: '10px 16px', borderBottom: '1px solid rgba(0,0,0,0.08)' } }, renderCloudSyncSettings()),
            // 单条详情视图：始终只展示 viewingEntry 这一条（Markdown 只读渲染，
            // 或 isEditingViewed 时换成下面的可编辑表单）——绝不把
            // notebookEntries 里筛选出的多条一次性堆叠展示成汇总列表。
            h(
              'div',
              { style: { flex: 1, overflowY: 'auto', padding: '20px 24px' } },
              isEditingViewed
                ? h(
                    'div',
                    { style: { maxWidth: 640 } },
                    h('div', { style: { fontWeight: 600, marginBottom: 10, fontSize: 13, color: '#6b7280' } }, '编辑条目'),
                    renderAddEntryForm({ quick: false, large: true }),
                  )
                : viewingEntry
                  ? h(
                      React.Fragment,
                      null,
                      h(
                        'div',
                        { style: { display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between', gap: 12, marginBottom: 14 } },
                        h(
                          'div',
                          { style: { minWidth: 0 } },
                          h('div', { style: { fontSize: 12, color: '#6b7280', marginBottom: 4 } },
                            `${viewingEntry.kind === 'credential' ? '🔒' : '📝'} ${kindNames[viewingEntry.kind] || viewingEntry.kind}`),
                          h('div', { style: { fontSize: 21, fontWeight: 700, color: '#111827', wordBreak: 'break-word' } }, viewingEntry.label),
                          ((Array.isArray(viewingEntry.tags) && viewingEntry.tags.length) || viewingEntry.dueDate)
                            ? h(
                                'div',
                                { style: { fontSize: 12, color: '#9ca3af', marginTop: 6 } },
                                [
                                  Array.isArray(viewingEntry.tags) && viewingEntry.tags.length ? '🏷️ ' + viewingEntry.tags.join(', ') : null,
                                  viewingEntry.dueDate ? '⏰ ' + viewingEntry.dueDate : null,
                                ].filter(Boolean).join('  '),
                              )
                            : null,
                        ),
                        h(
                          'div',
                          { style: { display: 'flex', gap: 6, flexShrink: 0 } },
                          h('button', { style: btnStyle, onClick: () => openEditEntry(viewingEntry) }, '✎ 编辑'),
                          h('button', { style: btnGhost, onClick: () => requestRemove(viewingEntry) }, '删除'),
                        ),
                      ),
                      h(
                        'div',
                        { style: { borderTop: '1px solid rgba(0,0,0,0.08)', paddingTop: 14, fontSize: 14, lineHeight: 1.6, color: '#1f2937' } },
                        viewingEntry.kind === 'credential'
                          ? h('div', { style: { fontFamily: 'ui-monospace, SFMono-Regular, Menlo, monospace' } }, viewingEntry.hint ?? '••••••••')
                          : renderMarkdown(viewingEntry.value),
                      ),
                    )
                  : h('div', { style: { color: '#6b7280' } }, selectedCategory || notebookSearch
                      ? '没有符合条件的条目。'
                      : '还没有条目，点左侧"＋ 添加条目"按钮新建第一条笔记吧。'),
            ),
          ),
        ),
      ),
  pendingDelete &&
    h(
      'div',
      {
        // Fixed backdrop above both the narrow panel and the expanded
        // notebook (order:9999 slot) so the confirmation is impossible
        // to miss or click through by accident.
        style: {
          position: 'fixed', inset: 0, background: 'rgba(0,0,0,0.4)',
          display: 'flex', alignItems: 'center', justifyContent: 'center',
          zIndex: 100000,
        },
        onClick: () => setPendingDelete(null),
      },
      h(
        'div',
        {
          style: {
            background: '#fff', borderRadius: 12, padding: 20, width: 300,
            boxShadow: '0 10px 30px rgba(0,0,0,0.25)', fontSize: 13,
          },
          onClick: (ev) => ev.stopPropagation(),
        },
        h('div', { style: { fontWeight: 600, fontSize: 14, marginBottom: 8 } }, '确认删除'),
        h(
          'div',
          { style: { color: '#4b5563', marginBottom: 16, lineHeight: 1.5 } },
          '确定要删除「' + pendingDelete.label + '」吗？此操作无法撤销。',
        ),
        h(
          'div',
          { style: { display: 'flex', justifyContent: 'flex-end', gap: 8 } },
          h('button', { style: btnGhost, onClick: () => setPendingDelete(null) }, '取消'),
          h(
            'button',
            {
              style: { ...btnStyle, background: '#dc2626', borderColor: '#dc2626' },
              onClick: confirmRemove,
            },
            '删除',
          ),
        ),
      ),
    ),
  );
}

export function apply(ctx) {
  try {
    if (!ctx || !ctx.slots) return;
    const ShellOverlay = ShellOverlayComponent;
    if (typeof ctx.slots.inject !== 'function') return;
    ctx.slots.inject('shell.overlay', () =>
      ctx.slots.register(
        { name: 'shell.overlay', id: 'memorypets-floating-pet', order: 9999, label: '记忆宠物' },
        ShellOverlay,
      ),
    );
  } catch {
    // 在非浏览器 fiber（如 Node 侧空扫描）里静默忽略
  }
}

export default { name, inject, apply };
