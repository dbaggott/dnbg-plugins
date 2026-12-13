/**
 * The opencode wrapper, loaded with a stand-in for opencode's plugin context
 * and driven with fixture events: registrations, rules injection, and dnbg's
 * shell checks run through the adapter, against a real git repository.
 *
 *   bun test opencode/
 */
import { beforeAll, describe, expect, test } from "bun:test"
import { execFileSync } from "node:child_process"
import { createHash } from "node:crypto"
import { mkdtempSync, readdirSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import path from "node:path"
import plugin, { PLUGINS, loadSkills, parseMarkdown, parseRunOutput, patchPaths } from "./plugin.ts"

const ROOT = path.resolve(import.meta.dirname, "..")
const TMP = mkdtempSync(path.join(tmpdir(), "dnbg-opencode-"))
const REPO = path.join(TMP, "repo")
const ROOT_SESSION = "ses_root0000000000000000000000"
const CHILD_SESSION = "ses_child000000000000000000000"

// Options and state of the test's own, so the operator's cannot answer.
process.env.XDG_CONFIG_HOME = path.join(TMP, "xdg-config")
process.env.XDG_STATE_HOME = path.join(TMP, "xdg-state")
process.env.DNBG_WORKFLOW_OWNERS = "acme-corp"
process.env.DNBG_WORKFLOW_SETUP_NOTICE = "false"
// The scripts run from this checkout, which no install prefix matches.
process.env.DNBG_HARNESS = "opencode"

const git = (...args: string[]) => execFileSync("git", ["-C", REPO, ...args], { stdio: "pipe" })

type Handler = (event: any) => unknown
const handlers: Record<string, Handler> = {}
const skills: any[] = []
const agents = new Map<string, any>()

const ctx = {
  app: { version: "2.5.1" },
  location: { directory: REPO },
  session: {
    get: async ({ sessionID }: { sessionID: string }) => ({
      id: sessionID,
      location: { directory: REPO },
      ...(sessionID === CHILD_SESSION ? { parentID: ROOT_SESSION } : {}),
    }),
    hook: async (name: string, fn: Handler) => void (handlers[`session.${name}`] = fn),
  },
  tool: { hook: async (name: string, fn: Handler) => void (handlers[`tool.${name}`] = fn) },
  shell: { hook: async (name: string, fn: Handler) => void (handlers[`shell.${name}`] = fn) },
  skill: { transform: async (fn: Handler) => fn({ add: (s: any) => skills.push(s) }) },
  agent: {
    transform: async (fn: Handler) =>
      fn({
        update: (id: string, edit: (a: any) => void) => {
          const a = agents.get(id) ?? { id, permissions: [] }
          edit(a)
          agents.set(id, a)
        },
      }),
  },
}

const before = (tool: string, input: object, sessionID = ROOT_SESSION) =>
  handlers["tool.execute.before"]({ tool, input, sessionID, agent: "build", id: "call_1" })

beforeAll(async () => {
  execFileSync("mkdir", ["-p", REPO])
  git("init", "-q")
  git("config", "user.email", "t@t")
  git("config", "user.name", "t")
  writeFileSync(path.join(REPO, "tracked.txt"), "tracked\n")
  git("add", "tracked.txt")
  git("commit", "-qm", "init")
  git("remote", "add", "origin", "git@github.com:acme-corp/repo.git")
  await plugin.setup(ctx)
})

describe("registration", () => {
  test("every shipped plugin's skills, under their <plugin>:<skill> ids", () => {
    const expected = PLUGINS.flatMap((p) =>
      readdirSync(path.join(ROOT, p, "skills")).map((s) => `${p}:${s}`),
    ).sort()
    expect(skills.map((s) => s.id).sort()).toEqual(expected)
    const gw = skills.find((s) => s.id === "dnbg-workflow:git-workflow")
    expect(gw.path).toBe(path.join(ROOT, "dnbg-workflow/skills/git-workflow/SKILL.md"))
    expect(gw.content.startsWith("---")).toBe(false)
    expect(gw.description.length).toBeGreaterThan(0)
  })

  test("a stray file beside the skill directories is passed over, and CRLF frontmatter reads", () => {
    const root = mkdtempSync(path.join(TMP, "root-"))
    for (const plugin of PLUGINS) {
      const dir = path.join(root, plugin, "skills", "one")
      execFileSync("mkdir", ["-p", dir])
      writeFileSync(path.join(dir, "SKILL.md"), "---\r\nname: one\r\ndescription: d\r\n---\r\nbody\r\n")
      writeFileSync(path.join(root, plugin, "skills", ".DS_Store"), "")
    }
    const loaded = loadSkills(root)
    expect(loaded.map((s) => s.id)).toEqual(PLUGINS.map((p) => `${p}:one`))
    expect(loaded[0].description).toBe("d")
  })

  test("no dnbg-comforts skill is registered", () => {
    expect(skills.some((s) => s.id.startsWith("dnbg-comforts:"))).toBe(false)
  })

  test("both orchestrate agents, as subagents that cannot ask the operator", () => {
    // The ids orchestrate and git-workflow dispatch them by.
    expect([...agents.keys()].sort()).toEqual(["dnbg-workflow:author-orchestrated", "dnbg-workflow:reviewer-orchestrated"])
    for (const a of agents.values()) {
      expect(a.mode).toBe("subagent")
      expect(a.description.length).toBeGreaterThan(0)
      const file = path.join(ROOT, "dnbg-workflow/agents", `${a.id.replace("dnbg-workflow:", "")}.md`)
      expect(a.instructions).toBe(parseMarkdown(file).body)
      expect(a.permissions).toContainEqual({ action: "question", resource: "*", effect: "deny" })
    }
  })
})

describe("shell checks through the wrapper", () => {
  test("an edit of a tracked file in a covered main checkout throws the check's reason", async () => {
    await expect(before("edit", { path: "tracked.txt", oldString: "a", newString: "b" })).rejects.toThrow(/worktree/)
  })

  test("a write of a new file in the same checkout passes", async () => {
    await expect(before("write", { path: "new.txt", content: "x" })).resolves.toBeUndefined()
  })

  test("a patch is checked per file it names", async () => {
    const patch = "*** Begin Patch\n*** Add File: other.txt\n+x\n*** Update File: tracked.txt\n@@\n-tracked\n+t\n*** End Patch"
    await expect(before("patch", { patchText: patch })).rejects.toThrow(/worktree/)
  })

  test("a bare gh issue create against a covered repo throws, naming issue-workflow", async () => {
    await expect(before("shell", { command: "gh issue create --repo acme-corp/repo --title t" })).rejects.toThrow(
      /issue-workflow/,
    )
  })

  test("an ordinary shell command passes, and is recorded for the liveness check", async () => {
    await expect(before("shell", { command: "echo hi" })).resolves.toBeUndefined()
    const calls = path.join(process.env.XDG_STATE_HOME!, "dnbg-plugins", "opencode", ROOT_SESSION, "calls")
    const key = createHash("sha256").update("echo hi").digest("hex")
    expect(readdirSync(path.join(calls, key)).filter((f) => f.startsWith("run."))).toHaveLength(1)
  })

  test("a tool no hook names passes untouched", async () => {
    await expect(before("read", { path: "tracked.txt" })).resolves.toBeUndefined()
  })

  test("every spawned shell carries its command and the client version", () => {
    const event = { command: "a 'b' \"c\"", env: {} as Record<string, string> }
    handlers["shell.create.before"](event)
    expect(event.env.DNBG_CALL_COMMAND).toBe("a 'b' \"c\"")
    expect(event.env.DNBG_OPENCODE_VERSION).toBe("2.5.1")
  })
})

describe("rules injection", () => {
  const context = async (sessionID: string) => {
    const event = { sessionID, agent: "build", system: [] as { type: string; text: string }[] }
    await handlers["session.context"](event)
    return event.system.map((p) => p.text).join("\n")
  }

  test("a main session gets the rules and opencode's capability block", async () => {
    const text = await context(ROOT_SESSION)
    expect(text).toContain("## Capabilities on this harness: opencode")
    expect(text).not.toContain("Capabilities on this harness: Claude Code")
  })

  test("a dispatched agent gets the same block", async () => {
    expect(await context(CHILD_SESSION)).toContain("## Capabilities on this harness: opencode")
  })
})

describe("parsing", () => {
  test("a patch's added, updated, deleted and moved-to paths", () => {
    const text = "*** Begin Patch\n*** Add File: a\n+x\n*** Update File: b\n*** Move to: c\n*** Delete File: d\n*** End Patch"
    expect(patchPaths(text)).toEqual(["a", "b", "c", "d"])
  })

  test("a run hook's JSON output splits into context and a notice", () => {
    expect(parseRunOutput('{"systemMessage":"n","hookSpecificOutput":{"additionalContext":"c"}}')).toEqual({
      context: "c",
      notice: "n",
    })
    expect(parseRunOutput("plain rules\n")).toEqual({ context: "plain rules", notice: "" })
  })
})
