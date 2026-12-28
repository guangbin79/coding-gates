// ocr-queue-gate.ts — V2 插件：包装 ocr_review 工具，机器级串行队列＋排队心跳。
// 背景：并发评审抢同一本地 GLM 端点曾致超时；排队等待期零服务调用＋零 env 写入会误触
// agora 僵态梯首档（1200s）——心跳 <cwd>/.review-loop/.ocr-queue-wait 全程（含排队窗口）
// 按间隔 touch，结束清。上游 open-code-review.ts 保持官方原样；本闸经 ctx.tool.transform
// 后注册包装——get 命中依赖部署名字典序排上游之后（install.sh 以 zz- 钉尾；opencode
// 2.6.3 实测：transform 按文件名字典序串行、每轮重建重放，裸名序反必 MISS）。锁
// ~/.opencodereview/review.lock：holder 子进程 flock -x＋stdin 持有（bun 1.3.14 无原生
// flock，实证固化），stdout 握手确认取得，父亡管道闭→holder 退→锁自释放，锁失败 fail-open。
// no-op：ocr_review 工具名消失（评审器更换）；绕过面：非工具路径直调 ocr CLI 不经本闸。OCR_QUEUE_HEARTBEAT_MS 调心跳（默认 30s）；OCR_QUEUE_DEBUG=1 留痕 .ocr-queue-gate.log。
import { spawn, type ChildProcess } from "node:child_process";
import { appendFileSync, closeSync, mkdirSync, openSync, rmSync, utimesSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
type ToolCtx = { sessionID?: string };
type Tool = { execute: (input: unknown, toolCtx: ToolCtx) => Promise<unknown>; __ocrQueueGated?: boolean };
type Editor = {
  get(name: string): Tool | undefined;
  update(name: string, fn: (tool: Tool) => void): unknown;
};
type Ctx = {
  tool: { transform(fn: (editor: Editor) => void): unknown };
  session: {
    get(i: { sessionID?: string }): Promise<{ location?: { directory?: string }; subpath?: string } | undefined>;
  };
  location?: { directory?: string };
};
type Lock = { release(): void };
const HB_MS = Math.max(50, Number.parseInt(process.env.OCR_QUEUE_HEARTBEAT_MS ?? "", 10) || 30_000);
const LOCK = join(homedir(), ".opencodereview", "review.lock");
const dbg = (cwd: string, line: string) => {
  if (process.env.OCR_QUEUE_DEBUG !== "1" || !cwd) return;
  try {
    mkdirSync(join(cwd, ".review-loop"), { recursive: true });
    appendFileSync(join(cwd, ".review-loop", ".ocr-queue-gate.log"), `[${new Date().toISOString()}] ${line}\n`);
  } catch {} // debug 落盘失败静默：观测面绝不反噬主流程
};
// 持锁子进程：flock -x <lock> -c 'echo LOCKED; cat >/dev/null'——stdout 握手确认取得；stdin
// 管道随父亡自动闭→holder 退→锁自释放（util-linux 2.39.3 实弹）；detached+组杀清尽 sh/cat。
const acquire = () =>
  new Promise<Lock | null>((res) => {
    try {
      mkdirSync(join(homedir(), ".opencodereview"), { recursive: true });
    } catch {} // 锁目录已在/不可建：flock spawn 侧会再报，走 fail-open
    let child: ChildProcess,
      settled = false,
      dead = false;
    const done = (v: Lock | null) => {
      if (!settled) {
        settled = true;
        res(v);
      }
    };
    try {
      child = spawn("flock", ["-x", LOCK, "-c", "echo LOCKED; cat > /dev/null"], {
        stdio: ["pipe", "pipe", "ignore"],
        detached: true,
      });
    } catch {
      return done(null);
    }
    child.on("error", () => done(null)); // flock 缺失等 spawn 失败：无锁直跑（fail-open）
    child.on("exit", () => {
      dead = true;
      done(null);
    }); // holder 意外退出：不挂死，无锁直跑；dead 兼防 pid 复用误杀
    (child.stdout as NonNullable<typeof child.stdout>).on("data", (d) => {
      // stdio pipe 恒有 stdout；保原 throw 语义不用 ?.（防永不 settle）
      if (String(d).includes("LOCKED"))
        done({
          release: () => {
            if (!dead)
              try {
                process.kill(-(child.pid as number), "SIGTERM");
              } catch {} // holder 已退/pid 复用：杀失败不重试（dead 兼防）
          },
        });
    });
  });
const heartbeat = (cwd: string) => {
  const dir = join(cwd, ".review-loop"),
    file = join(dir, ".ocr-queue-wait");
  const touch = () => {
    try {
      mkdirSync(dir, { recursive: true });
      try {
        utimesSync(file, new Date(), new Date());
      } catch {
        closeSync(openSync(file, "a"));
      }
    } catch {} // 心跳文件建不成（竞态）：下个间隔重试，不阻塞排队
  };
  touch();
  const t = setInterval(touch, HB_MS);
  if (t.unref) t.unref();
  return {
    stop: () => {
      clearInterval(t);
      try {
        rmSync(file);
      } catch {} // 已被他处清理：幂等
    },
  };
};
const cwdOf = async (ctx: Ctx, sessionID: string | undefined) => {
  try {
    const s = await ctx.session.get({ sessionID }),
      d = s?.location?.directory ?? "",
      sp = s?.subpath;
    return (!sp ? d : join(d, sp)) || ctx.location?.directory || "";
  } catch {
    return ctx.location?.directory || "";
  }
};
export default {
  id: "ocr-queue-gate",
  async setup(ctx: Ctx) {
    await ctx.tool.transform((editor) => {
      const t = editor.get("ocr_review");
      dbg(
        ctx.location?.directory || process.cwd(),
        `transform: get ocr_review=${t && typeof t.execute === "function" ? (t.__ocrQueueGated ? "HIT(gated)-skip" : "HIT") : "MISS"}`,
      );
      if (!t || t.__ocrQueueGated || typeof t.execute !== "function") return; // 工具名消失／已包装：no-op（幂等）
      editor.update("ocr_review", (tool) => {
        const orig = tool.execute;
        tool.__ocrQueueGated = true;
        tool.execute = async (input, toolCtx) => {
          const cwd = await cwdOf(ctx, toolCtx?.sessionID);
          let hb: ReturnType<typeof heartbeat> | null = null,
            rel: Lock | null = null;
          try {
            if (cwd) hb = heartbeat(cwd); // 心跳覆盖排队窗口（僵态梯成因面）
            rel = await acquire();
            dbg(cwd, rel ? "locked: run" : "lock-unavailable: fail-open run");
            return await orig.call(tool, input, toolCtx); // call(tool)：兼容未来 method 形态 execute 的 this 依赖
          } finally {
            if (hb) hb.stop();
            if (rel) rel.release();
          }
        };
      });
    });
  },
};
