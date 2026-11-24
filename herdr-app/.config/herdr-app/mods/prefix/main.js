// tmux-style prefix: keys.json binds ctrl-b to "mod.open:prefix". This popup is
// the PREFIX indicator; it takes the next key, runs the tmux action, and closes.
import { View, div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { run, hc, props, focused, closeOverlay, nextCommand, theme } from "herdr";

// tmux default keys -> herdr-app commands. `pane` is filled with the pane that
// had focus when the prefix was pressed.
const BY_CHAR = {
  c: ["tab.new"],                             // new-window
  n: ["tab.next"],                            // next-window
  p: ["tab.prev"],                            // previous-window
  "%": ["pane.split", { direction: "right" }, "pane"], // split-window -h
  '"': ["pane.split", { direction: "down" }, "pane"],  // split-window -v
  x: ["pane.close", {}, "pane"],              // kill-pane
  "&": ["tab.close"],                         // kill-window
  z: ["pane.zoom", {}, "pane"],               // resize-pane -Z
  ",": ["tab.rename"],                        // rename-window
  T: ["tab.rename"],                          // herdr TUI default: prefix+shift+t
  N: ["space.new"],                           // herdr TUI default: prefix+shift+n (new workspace)
  $: ["space.rename"],                        // rename-session
  "(": ["space.prev"],                        // switch-client -p
  ")": ["space.next"],                        // switch-client -n
  w: ["mod.open", { name: "picker" }],        // choose-tree
  s: ["mod.open", { name: "picker" }],        // choose-tree -s
  "?": ["app.help"],                          // list-keys
  ":": ["app.palette"],                       // command-prompt
  d: ["window.close"],                        // detach-client (terminals keep running)
};
for (let i = 1; i <= 9; i++) BY_CHAR[String(i)] = ["tab.select", { index: i }]; // select-window
const ARROWS = { left: "left", right: "right", up: "up", down: "down" };       // select-pane
const MODIFIERS = new Set(["shift", "control", "ctrl", "alt", "cmd", "platform", "function", "fn"]);

export default class Prefix extends View {
  init(_props, cx) {
    const f = focused();
    this.pane = f?.pane ?? null;
    this.terminal = f?.terminal ?? null;
    this.done = false;
    this.handle = cx.focus_handle();
    this.handle.focus();
    cx.timer.after(30, () => { if (!this.done) this.handle.focus(); });
    // prefix then ctrl-b: keys.json "mod:prefix" sends it here as "literal".
    cx.spawn(async () => {
      for (;;) {
        const c = await nextCommand();
        if (c === "literal") this.sendPrefix();
      }
    });
  }

  close(refocus) {
    if (this.done) return;
    this.done = true;
    closeOverlay(props().overlay);
    if (refocus && this.pane) run("pane.focus", { pane: this.pane });
  }

  sendPrefix() {
    this.close(true);
    if (this.terminal) hc(["keys", this.terminal, "ctrl+b"]);
  }

  key(e, cx) {
    if (MODIFIERS.has(e.key)) return;
    if (e.keystroke === "ctrl-b") return; // handled by the "mod:prefix" binding
    cx.stop_propagation();
    const plain = !e.modifiers?.control && !e.modifiers?.alt && !e.modifiers?.platform;
    let action = null;
    if (plain && ARROWS[e.key]) {
      this.close(true);
      run("pane.go", { direction: ARROWS[e.key] });
      return;
    }
    if (plain && e.key_char) action = BY_CHAR[e.key_char];
    if (!action) { this.close(true); return; } // escape or unbound key: like tmux, do nothing
    const [name, args = {}, target] = action;
    this.close(target === "pane");
    run(name, target === "pane" && this.pane ? { ...args, pane: this.pane } : args);
  }

  render() {
    const t = theme();
    const cap = (k) => h_flex().h(20).min_w(20).px(5).items_center().justify_center().rounded(5)
      .bg(t.raised).border_1().border_color(t.border).text_size(11).font_medium().text_color(t.foreground).child(k);
    const hint = (k, label) => h_flex().items_center().gap(6).child(cap(k))
      .child(div().text_size(12).text_color(t.muted).child(label));
    // frame "none" in mod.json: this capsule is the whole overlay.
    return h_flex().id("prefix").track_focus(this.handle).on_key_down((e, cx) => this.key(e, cx))
      .on_mouse_down_out(() => this.close(false)) // a "window" overlay doesn't close on outside clicks
      .h(40).pl(6).pr(14).gap(14).items_center().rounded_full()
      .bg(t.popover).border_1().border_color(t.border).shadow_lg()
      .child(h_flex().h(28).px(12).items_center().rounded_full().bg(t.accent)
        .text_color(t.accent_foreground ?? t.background).text_size(11.5).font_semibold().child("PREFIX"))
      .child(hint("%", "split"))
      .child(hint('"', "stack"))
      .child(hint("c", "tab"))
      .child(div().w(1).h(16).bg(t.border))
      .child(hint("esc", "cancel"));
  }
}
