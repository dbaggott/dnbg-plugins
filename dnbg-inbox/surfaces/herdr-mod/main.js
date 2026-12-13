// The dnbg-inbox queue: one group per agent, its cards beneath, from
// `dnbg-inbox ls --json` on every machine with agents. Navigate actions run
// here; effect actions run `dnbg-inbox act` on the agent's machine.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { exec, run, terminals, theme, setBadge, checking } from "herdr";
import { actArgs, actOutcome, agentMachines, agentsKey, badgeText, groupByAgent, navigation, parseItemList } from "./inbox.js";

// For the facts the core reads from GitHub, which no terminal change announces.
const SLOW_REFRESH_MS = 60000;
const SNOOZE_LENGTHS = ["15m", "1h", "4h"];
// Herdr runs programs with the login shell's PATH, not an interactive shell's.
const NOT_STARTED_HINT = "Install dnbg-inbox into a folder on that machine's login-shell PATH, as dnbg-inbox/README.md says.";

export default class Inbox extends View {
  init(_props, cx) {
    this.groups = [];
    this.failures = [];
    this.messages = new Map();
    this.busy = new Set();
    // The press waiting on the operator: { key, itemId, machine, action, input? }.
    this.pending = null;
    this.badge = undefined;
    this.seen = null;
    this.fetching = false;
    this.again = false;
    if (checking()) return;
    cx.timer.every(SLOW_REFRESH_MS, (cx) => this.refresh(cx));
  }

  refresh(cx) {
    if (checking()) return;
    if (this.fetching) { this.again = true; return; }
    this.fetching = true;
    const machines = agentMachines(terminals());
    cx.spawn(async (cx) => {
      try {
        const answers = await Promise.all(machines.map(async (machine) => {
          let r;
          try {
            r = await exec("dnbg-inbox", ["ls", "--json"], { on: machine });
          } catch (e) {
            return { machine, items: [], error: `${e?.message ?? e}. ${NOT_STARTED_HINT}` };
          }
          try {
            if (r.code !== 0) throw new Error(r.stderr.trim() || `exited ${r.code}`);
            return { machine, items: parseItemList(r.stdout) };
          } catch (e) {
            return { machine, items: [], error: String(e?.message ?? e) };
          }
        }));
        this.groups = groupByAgent(answers);
        this.failures = answers.filter((a) => a.error);
        const live = new Set(this.groups.flatMap((g) => g.cards.map((c) => c.key)));
        for (const key of this.messages.keys()) if (!live.has(key)) this.messages.delete(key);
        const badge = badgeText(live.size);
        if (badge !== this.badge) { this.badge = badge; setBadge(badge); }
      } finally {
        this.fetching = false;
        cx.notify();
        if (this.again) { this.again = false; this.refresh(cx); }
      }
    });
  }

  press(cx, key, itemId, machine, action) {
    if (action.kind === "navigate") {
      const to = navigation(machine, action);
      if (to.terminal) run("agent.focus", { terminal: to.terminal });
      else cx.open_url(to.url);
      return;
    }
    if (!action.input) { this.act(cx, key, itemId, machine, action, null); return; }
    this.cancel();
    this.pending = { key, itemId, machine, action };
    if (action.input === "text") {
      const input = InputState.new({ placeholder: "Reply" });
      input.on("submit", (_e, cx) => this.submitText(cx));
      this.pending.input = input;
      input.focus();
    }
    cx.notify();
  }

  submitText(cx) {
    const p = this.pending;
    const text = p.input.value();
    if (!text.trim()) return;
    this.cancel();
    this.act(cx, p.key, p.itemId, p.machine, p.action, text);
  }

  cancel() {
    this.pending?.input?.release();
    this.pending = null;
  }

  act(cx, key, itemId, machine, action, input) {
    this.busy.add(key);
    this.messages.delete(key);
    cx.notify();
    cx.spawn(async (cx) => {
      let outcome;
      try {
        outcome = actOutcome(await exec("dnbg-inbox", actArgs(itemId, action, input), { on: machine }));
      } catch (e) {
        outcome = { refetch: false, message: String(e?.message ?? e) };
      }
      this.busy.delete(key);
      if (outcome.message) this.messages.set(key, outcome.message);
      if (outcome.refetch) this.refresh(cx);
      cx.notify();
    });
  }

  button(id, label, onClick, disabled) {
    const t = theme();
    return h_flex().id(id).h(22).px(8).items_center().rounded(6).border_1().border_color(t.input)
      .bg(t.raised).text_size(11.5).text_color(disabled ? t.dim : t.foreground)
      .when(!disabled, (el) => el.cursor_pointer().hover((s) => s.bg(t.hover)).on_click(onClick))
      .child(label);
  }

  // The buttons of one card or group header, with what a pending press of
  // theirs asks for beneath them.
  actions(key, itemId, machine, actions) {
    const t = theme();
    const busy = this.busy.has(key);
    const row = h_flex().gap(6).flex_wrap().children(actions.map((a) =>
      this.button(`${key}-${a.id}`, a.label, (_e, cx) => { cx.stop_propagation(); this.press(cx, key, itemId, machine, a); }, busy)));
    const p = this.pending?.key === key ? this.pending : null;
    if (!p) return row;
    const close = this.button(`${key}-cancel`, "Cancel", (_e, cx) => { this.cancel(); cx.notify(); });
    if (p.action.input === "duration") {
      return v_flex().gap(6).child(row).child(h_flex().gap(6).items_center()
        .child(div().text_size(11.5).text_color(t.muted).child(`${p.action.label} for`))
        .children(SNOOZE_LENGTHS.map((d) => this.button(`${key}-for-${d}`, d, (_e, cx) => { this.cancel(); this.act(cx, key, itemId, machine, p.action, d); })))
        .child(close));
    }
    return v_flex().gap(6).child(row).child(h_flex().gap(6).items_center()
      .child(Input.new(p.input).flex_1().h(26).px(8).rounded(6).border_1().border_color(t.accent).bg(t.background).text_size(12).text_color(t.foreground))
      .child(this.button(`${key}-send`, "Send", (_e, cx) => this.submitText(cx)))
      .child(close));
  }

  card(group, card) {
    const t = theme();
    const { item } = card;
    const lines = (text) => text.split("\n").map((line) => div().child(line || " "));
    return v_flex().id(card.key).gap(6).p(8).rounded(8).border_1().border_color(t.border).bg(t.background)
      .child(div().text_size(10.5).text_color(t.dim).child(item.ask.kind))
      .child(v_flex().text_size(12.5).text_color(t.foreground).children(lines(item.ask.text)))
      .when(Boolean(item.ask.options?.length), (el) => el.child(v_flex().text_size(12).text_color(t.muted)
        .children(item.ask.options.map((o, i) => div().child(`${i + 1}. ${o}`)))))
      .when(Boolean(item.ask.command), (el) => el.child(div().p(4).rounded(4).bg(t.surface).text_size(11.5).text_color(t.muted).child(item.ask.command)))
      .when(Boolean(item.subject), (el) => el.child(v_flex().text_size(11.5).text_color(t.muted)
        .child(div().truncate().child(item.subject.url))
        .children((item.subject.facts ?? []).map((f) => div().child(`${f.name}: ${f.value}`)))))
      .when(this.messages.has(card.key), (el) => el.child(div().text_size(11.5).text_color(t.blocked).child(this.messages.get(card.key))))
      .child(this.actions(card.key, item.id, group.machine, card.actions));
  }

  group(group) {
    const t = theme();
    return v_flex().gap(6)
      .child(v_flex().gap(4)
        .child(h_flex().gap(6).items_center()
          .child(div().w(7).h(7).rounded(4).bg(t[group.agent.status] ?? t.unknown))
          .child(div().flex_1().truncate().text_size(12.5).font_semibold().text_color(t.foreground).child(group.agent.title || group.agent.address)))
        .child(div().truncate().text_size(11).text_color(t.dim).child(group.agent.where))
        .child(this.actions(group.key, group.actionItem, group.machine, group.actions)))
      .children(group.cards.map((c) => this.card(group, c)));
  }

  render(cx) {
    const key = agentsKey(terminals());
    if (key !== this.seen) { this.seen = key; this.refresh(cx); }
    const t = theme();
    const where = (m) => m ?? "this computer";
    return v_flex().id("dnbg-inbox").size_full().bg(t.surface).p(10).gap(12).overflow_y_scrollbar()
      .children(this.failures.map((f) => div().text_size(11.5).text_color(t.blocked).child(`${where(f.machine)}: ${f.error}`)))
      .when(!this.groups.length && !this.failures.length, (el) => el.child(div().text_size(12).text_color(t.dim).child("Nothing waiting")))
      .children(this.groups.map((g) => this.group(g)));
  }

  async close() {
    this.cancel();
  }
}
