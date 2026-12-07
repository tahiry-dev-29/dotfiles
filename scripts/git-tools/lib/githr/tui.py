#!/usr/bin/env python3
"""Persistent curses dashboard for githr, styled after dev-status."""
from __future__ import annotations

import curses
import os
import subprocess
import sys
import tempfile
import time
from typing import Optional

TABS = ["STATUS", "HISTORY", "WORKTREES", "BRANCHES"]
CATEGORIES = ["LOCAL", "MERGED", "UNMERGED", "DELETED HISTORY", "REMOTE"]


class GithrApp:
    def __init__(self, screen, root: str, cli: str, preview: str, initial: str, selected_ref: str):
        self.screen = screen
        self.root = root
        self.cli = cli
        self.preview_script = preview
        self.current_tab = TABS.index(initial) if initial in TABS else 0
        self.selected_ref = selected_ref
        self.branch_category = 0
        self.cursors = [0] * len(TABS)
        self.search = [""] * len(TABS)
        self.rows: list[list[str]] = [[] for _ in TABS]
        self.status = "Ready"
        self.status_at = time.time()
        self.focus_category = False
        self.preview_cache = {}
        self.summary_cache = (0.0, "")
        self.colors()
        self.refresh()

    def colors(self):
        curses.start_color()
        curses.use_default_colors()
        for pair, fg, bg in (
            (1, curses.COLOR_CYAN, -1), (2, curses.COLOR_GREEN, -1),
            (3, curses.COLOR_RED, -1), (4, curses.COLOR_YELLOW, -1),
            (5, curses.COLOR_WHITE, curses.COLOR_BLUE),
            (6, curses.COLOR_MAGENTA, -1), (7, curses.COLOR_BLACK, curses.COLOR_CYAN),
        ):
            try:
                curses.init_pair(pair, fg, bg)
            except curses.error:
                pass

    def set_status(self, message: str):
        self.status = message
        self.status_at = time.time()

    def environment(self, tab: Optional[str] = None):
        env = os.environ.copy()
        env["GITHR_REPO"] = self.root
        env["GITHR_CONTEXT"] = tab or TABS[self.current_tab]
        env["GITHR_BRANCH_FILTER"] = CATEGORIES[self.branch_category].replace(" ", "_")
        if CATEGORIES[self.branch_category] == "DELETED HISTORY":
            env["GITHR_BRANCH_FILTER"] = "DELETED"
        return env

    def refresh(self):
        self.preview_cache.clear()
        for idx, tab in enumerate(TABS):
            env = self.environment(tab)
            if tab == "BRANCHES":
                env["GITHR_BRANCH_FILTER"] = "DELETED" if CATEGORIES[self.branch_category] == "DELETED HISTORY" else CATEGORIES[self.branch_category].replace(" ", "_")
            if tab == "HISTORY" and self.selected_ref:
                env["GITHR_SELECTED_BRANCH"] = self.selected_ref
            try:
                result = subprocess.run([self.cli, "--render-rows"], cwd=self.root, env=env,
                                        capture_output=True, text=True, check=False)
                parsed = [line.split("\t") for line in result.stdout.splitlines() if line]
                self.rows[idx] = parsed if result.returncode == 0 else []
                if result.returncode:
                    self.set_status(result.stderr.strip() or f"Could not refresh {tab.lower()}.")
            except OSError as exc:
                self.rows[idx] = []
                self.set_status(f"Refresh failed: {exc}")
            self.cursors[idx] = min(self.cursors[idx], max(0, len(self.rows[idx]) - 1))

    def filtered(self, tab_index: Optional[int] = None):
        idx = self.current_tab if tab_index is None else tab_index
        query = self.search[idx].casefold().strip()
        data = self.rows[idx]
        if not query:
            return list(enumerate(data))
        return [(i, row) for i, row in enumerate(data) if query in " ".join(row[1:]).casefold()]

    def selected_row(self):
        items = self.filtered()
        cursor = min(self.cursors[self.current_tab], max(0, len(items) - 1))
        self.cursors[self.current_tab] = cursor
        return items[cursor][1] if items else None

    def safe_add(self, y: int, x: int, text: str, attr=curses.A_NORMAL, width: Optional[int] = None):
        h, w = self.screen.getmaxyx()
        if y < 0 or y >= h or x < 0 or x >= w:
            return
        room = w - x - 1 if width is None else min(width, w - x - 1)
        if room <= 0:
            return
        text = str(text)
        if len(text) > room:
            text = text[:max(0, room - 1)] + "…"
        try:
            self.screen.addstr(y, x, text, attr)
        except curses.error:
            pass

    def box(self, y: int, x: int, h: int, w: int, title: str):
        if h < 2 or w < 2:
            return
        try:
            self.screen.addstr(y, x, "┌" + "─" * (w - 2) + "┐")
            for row in range(1, h - 1):
                self.screen.addstr(y + row, x, "│" + " " * (w - 2) + "│")
            self.screen.addstr(y + h - 1, x, "└" + "─" * (w - 2) + "┘")
            if title and len(title) < w - 4:
                self.safe_add(y, x + 2, f" {title} ", curses.A_BOLD | curses.color_pair(1), w - 4)
        except curses.error:
            pass

    def detail_lines(self, row: Optional[list[str]]):
        if not row:
            return ["No item selected."]
        key = (TABS[self.current_tab], tuple(row))
        if key in self.preview_cache:
            return self.preview_cache[key]
        fd, name = tempfile.mkstemp(prefix="githr-preview-")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as stream:
                stream.write("\t".join(row) + "\n")
            env = self.environment()
            env["GITHR_ROWS_FILE"] = name
            env.pop("GITHR_CATEGORY_SIDE", None)
            result = subprocess.run(["bash", self.preview_script, row[0]], cwd=self.root, env=env,
                                    capture_output=True, text=True, check=False)
            lines = result.stdout.splitlines() or ["Details unavailable."]
            self.preview_cache[key] = lines
            return lines
        except OSError as exc:
            lines = [f"Preview failed: {exc}"]
            self.preview_cache[key] = lines
            return lines
        finally:
            try:
                os.unlink(name)
            except OSError:
                pass

    def summary(self):
        if time.monotonic() - self.summary_cache[0] < 1.5:
            return self.summary_cache[1]
        branch = subprocess.run(["git", "-C", self.root, "branch", "--show-current"], capture_output=True, text=True).stdout.strip() or "detached"
        changes = len(subprocess.run(["git", "-C", self.root, "status", "--porcelain"], capture_output=True, text=True).stdout.splitlines())
        worktrees = max(0, len(self.rows[2]))
        branches = len(self.rows[3])
        value = f"{branch} · {'clean' if not changes else str(changes) + ' changes'} · {worktrees}wt · {branches}br"
        self.summary_cache = (time.monotonic(), value)
        return value

    def draw_tabs(self, width):
        x = 2
        for i, tab in enumerate(TABS):
            label = f" [ {tab} ] "
            attr = curses.A_BOLD | curses.color_pair(7 if i == self.current_tab else 1)
            self.safe_add(2, x, label, attr, max(0, width - x - 2))
            x += len(label) + 1

    def draw_rows(self, y: int, x: int, height: int, width: int, rows, cursor: int, branch_list=False):
        visible = max(0, height - 2)
        start = max(0, cursor - visible // 2)
        for off, (_original, row) in enumerate(rows[start:start + visible]):
            focused = start + off == cursor
            if branch_list:
                title = row[1] if len(row) > 1 else ""
            else:
                title = row[1] if len(row) > 1 else ""
            self.safe_add(y + 1 + off, x + 1, title,
                          curses.color_pair(5) if focused else curses.A_NORMAL, width - 2)

    def render(self):
        self.screen.erase()
        h, w = self.screen.getmaxyx()
        if h < 12 or w < 40:
            self.safe_add(0, 1, "Terminal too small; resize to at least 40×12.", curses.color_pair(3))
            self.screen.refresh()
            return
        self.safe_add(0, 2, "GITHR", curses.A_BOLD | curses.color_pair(1))
        summary = self.summary()
        if w > len(summary) + 16:
            self.safe_add(0, w - len(summary) - 3, summary, curses.color_pair(2))
        self.draw_tabs(w)
        content_y = 4
        footer_y = h - 3
        content_h = footer_y - content_y
        tab = TABS[self.current_tab]
        selected = self.selected_row()
        filtered = self.filtered()
        wide = w >= 84

        if tab == "BRANCHES":
            if wide:
                side_w = max(22, int(w * .24))
                list_x = side_w + 2
                self.box(content_y, 1, content_h, side_w, "BRANCH CATEGORIES")
                self.box(content_y, list_x, content_h, w - list_x - 1, "BRANCH LIST")
                for i, category in enumerate(CATEGORIES):
                    if i == self.branch_category:
                        attr = curses.color_pair(5) if self.focus_category else curses.A_BOLD | curses.color_pair(1)
                        self.safe_add(content_y + 1 + i, 3, "> " + category, attr, side_w - 4)
                self.draw_rows(content_y, list_x, content_h, w - list_x - 1, filtered, self.cursors[3], True)
            else:
                if content_h < 8:
                    self.safe_add(content_y, 2, f"CATEGORY  > {CATEGORIES[self.branch_category]}  (f next)", curses.A_BOLD | curses.color_pair(1), w - 4)
                    list_y = content_y + 1
                    list_h = max(2, content_h - 1)
                else:
                    cat_h = min(len(CATEGORIES) + 2, max(5, content_h // 3))
                    self.box(content_y, 1, cat_h, w - 2, "BRANCH CATEGORY")
                    for i, category in enumerate(CATEGORIES[:cat_h - 2]):
                        attr = curses.color_pair(5) if i == self.branch_category else curses.A_NORMAL
                        self.safe_add(content_y + 1 + i, 3, ("> " if i == self.branch_category else "  ") + category, attr, w - 6)
                    list_y = content_y + cat_h
                    list_h = content_h - cat_h
                self.box(list_y, 1, list_h, w - 2, "BRANCH LIST")
                self.draw_rows(list_y, 1, list_h, w - 2, filtered, self.cursors[3], True)
        else:
            if wide:
                list_w = max(34, int(w * .46))
                detail_x = list_w + 3
                self.box(content_y, 1, content_h, list_w + 2, f"{tab} LIST" + (f" · /{self.search[self.current_tab]}" if self.search[self.current_tab] else ""))
                self.box(content_y, detail_x, content_h, w - detail_x - 1, "FILE" if tab == "STATUS" else ("COMMIT" if tab == "HISTORY" else "WORKTREE DETAILS"))
                self.draw_rows(content_y, 2, content_h, list_w, filtered, self.cursors[self.current_tab])
                details = self.detail_lines(selected)
                detail_w = w - detail_x - 4
                for i, line in enumerate(details[:content_h - 2]):
                    self.safe_add(content_y + 1 + i, detail_x + 2, line, curses.A_NORMAL, detail_w)
            else:
                list_h = max(4, content_h // 2)
                self.box(content_y, 1, list_h, w - 2, f"{tab} LIST")
                self.draw_rows(content_y, 1, list_h, w - 2, filtered, self.cursors[self.current_tab])
                detail_y = content_y + list_h
                detail_h = content_h - list_h
                if detail_h >= 3:
                    self.box(detail_y, 1, detail_h, w - 2, "DETAILS")
                    details = self.detail_lines(selected)
                    for i, line in enumerate(details[:detail_h - 2]):
                        self.safe_add(detail_y + 1 + i, 3, line, curses.A_NORMAL, w - 5)

        global_hint = "↑↓ Move  ←→/1-4 Tabs  s Sources  ? Help  q Quit"
        if w < 60:
            global_hint = "↑↓ Move  ←→ Tabs  s Src  ? Help  q Quit"
        if self.search[self.current_tab]:
            action_hint = f"FILTER /{self.search[self.current_tab]} · Enter/Esc Done"
        elif tab == "STATUS":
            action_hint = "Enter Review  o Open  d Diff  / Search"
        elif tab == "HISTORY":
            action_hint = "Enter Actions  d Diff  y Copy SHA  / Search"
        elif tab == "WORKTREES":
            action_hint = "Enter/a Actions  / Search  r Refresh  c Compare"
        else:
            action_hint = "Tab Categories  f Next  Enter Actions  / Search"
        self.safe_add(footer_y, 2, global_hint, curses.A_DIM | curses.A_BOLD, w - 4)
        self.safe_add(footer_y + 1, 2, action_hint, curses.A_DIM | curses.A_BOLD, w - 4)
        self.safe_add(footer_y + 2, 2, f"[{self.status}]", curses.color_pair(1), w - 4)
        self.screen.refresh()

    def modal(self, title: str, options: list[str]):
        h, w = self.screen.getmaxyx()
        box_h = min(len(options) + 4, h - 2)
        box_w = min(max(map(len, options), default=20) + 8, w - 4)
        y, x = max(1, (h - box_h) // 2), max(1, (w - box_w) // 2)
        win = curses.newwin(box_h, box_w, y, x)
        win.keypad(True)
        cursor = 0
        while True:
            win.erase(); win.box()
            try: win.addstr(0, 2, f" {title} ", curses.A_BOLD | curses.color_pair(1))
            except curses.error: pass
            for i, option in enumerate(options[:box_h - 3]):
                try: win.addstr(i + 1, 2, option[:box_w - 4], curses.color_pair(5) if i == cursor else curses.A_NORMAL)
                except curses.error: pass
            try: win.addstr(box_h - 1, 2, " Enter Select · Esc Back "[:box_w - 4], curses.A_DIM)
            except curses.error: pass
            win.refresh()
            key = win.getch()
            if key in (curses.KEY_UP, ord('k')): cursor = (cursor - 1) % len(options)
            elif key in (curses.KEY_DOWN, ord('j')): cursor = (cursor + 1) % len(options)
            elif key in (10, 13, curses.KEY_ENTER): return options[cursor]
            elif key in (27, ord('q')): return None

    def input_modal(self, title: str):
        h, w = self.screen.getmaxyx()
        win = curses.newwin(5, min(w - 4, 76), max(1, h // 2 - 2), 2)
        win.keypad(True); curses.echo(); curses.curs_set(1)
        try:
            win.box(); win.addstr(1, 2, title[:win.getmaxyx()[1] - 4], curses.A_BOLD | curses.color_pair(1))
            win.addstr(2, 2, "> "); win.refresh()
            value = win.getstr(2, 4, max(1, win.getmaxyx()[1] - 7)).decode(errors="replace")
            return value
        except curses.error:
            return ""
        finally:
            curses.noecho(); curses.curs_set(0)

    def help(self):
        lines = ["↑↓ / j k   Move selection", "←→ / h l   Switch tabs", "1-4        Jump to tab", "/          Search current list", "r          Refresh repository", "Enter      Review / contextual actions", "s          Sources (PRs, issues, tags, remotes, compare)", "o          Open selected file (Status)", "d          Side-by-side review", "y          Copy full commit SHA", "Tab/f/[ ]  Branch categories (Branches tab)", "Esc        Back from dialog or review", "q          Quit githr"]
        self.message_modal("GITHR SHORTCUTS", lines)

    def message_modal(self, title: str, lines: list[str]):
        h, w = self.screen.getmaxyx(); bh = min(len(lines) + 4, h - 2); bw = min(max((len(x) for x in lines), default=25) + 6, w - 4)
        win = curses.newwin(bh, bw, max(1, (h-bh)//2), max(1, (w-bw)//2)); win.box()
        try:
            win.addstr(0, 2, f" {title} ", curses.A_BOLD | curses.color_pair(1))
            for i, line in enumerate(lines[:bh-3]): win.addstr(i+1, 2, line[:bw-4])
            win.addstr(bh-1, 2, " Press any key ", curses.A_DIM)
        except curses.error: pass
        win.refresh(); win.getch()

    def run_external(self, action: str, row: list[str], context: Optional[str] = None):
        context = context or TABS[self.current_tab]
        fields = row[2:]
        cmd = [self.cli, "--dispatch", self.root, context, action, *fields]
        if action in ("Review inline", "Review side-by-side", "Review commit", "Compare branches"):
            env = self.environment(context)
            env["GITHR_DIFF_PAGING"] = "always"
            env["GITHR_DIFF_COLOR"] = "always"
            if action == "Compare branches":
                cmd = [self.cli, "--dispatch", self.root, context, action, *row]
            # Let delta/less own the terminal: this preserves full-screen paging,
            # terminal width, and the renderer's syntax highlighting.
            self.screen.refresh()
            curses.def_prog_mode()
            curses.endwin()
            try:
                result = subprocess.run(cmd, cwd=self.root, env=env, check=False)
            except OSError as exc:
                curses.reset_prog_mode(); self.screen.refresh()
                self.set_status(f"Could not start review: {exc}")
                return
            finally:
                try:
                    curses.reset_prog_mode()
                    curses.curs_set(0)
                    self.screen.clearok(True)
                    self.screen.refresh()
                except curses.error:
                    pass
            if result.returncode:
                self.set_status(f"Review failed (exit {result.returncode}).")
            else:
                self.set_status("Review closed.")
            return
        curses.def_prog_mode(); curses.endwin()
        try:
            result = subprocess.run(cmd, cwd=self.root, env=self.environment(context), check=False)
        except OSError as exc:
            curses.reset_prog_mode(); self.screen.refresh()
            self.set_status(f"Could not start action: {exc}")
            return
        curses.reset_prog_mode(); self.screen.refresh()
        self.set_status("Action completed." if result.returncode == 0 else f"Action failed (exit {result.returncode}).")
        self.refresh()

    def source_browser(self):
        sources = ["Pull Requests", "Issues", "Tags", "Remote Branches", "Compare Branches", "Create Pull Request", "Back"]
        source = self.modal("REPOSITORY SOURCES", sources)
        if not source or source == "Back": return
        if source == "Create Pull Request":
            self.run_external("Create pull request", ["", ""], "SOURCES")
            return
        if source == "Compare Branches":
            # Only local branches are valid compare endpoints (refs/heads/...).
            branches = sorted({
                subprocess.run(["git", "-C", self.root, "branch", "--format=%(refname:short)"],
                               capture_output=True, text=True).stdout.split()
            })
            if not branches:
                self.message_modal("COMPARE", ["No local branches to compare."]); return
            left = self.modal("COMPARE BASE", branches + ["Back"])
            if not left or left == "Back": return
            right = self.modal("COMPARE HEAD", branches + ["Back"])
            if not right or right == "Back": return
            self.run_external("Compare branches", [left, right], "SOURCES")
            return
        kind = {"Pull Requests": "PRS", "Issues": "ISSUES", "Tags": "TAGS", "Remote Branches": "REMOTES"}[source]
        env = self.environment("SOURCES")
        try:
            result = subprocess.run([self.cli, "--render-sources", kind], cwd=self.root, env=env,
                                    capture_output=True, text=True, check=False)
        except OSError as exc:
            self.message_modal("SOURCE ERROR", [str(exc)]); return
        if result.returncode:
            self.message_modal("SOURCE ERROR", (result.stderr or f"Could not load {source}.").splitlines()); return
        rows = [line.split("\t") for line in result.stdout.splitlines() if line]
        if not rows:
            self.message_modal(source.upper(), [f"No {source.lower()} found.", "For GitHub data, check gh auth status and the repository remote."])
            return
        selected = self.modal(source.upper(), [row[0] for row in rows] + ["Back"])
        if not selected or selected == "Back": return
        row = next((item for item in rows if item[0] == selected), None)
        if not row: return
        if kind == "PRS": actions = ["Inspect PR", "Open PR on GitHub", "Create PR worktree", "Back"]
        elif kind == "ISSUES": actions = ["Inspect issue", "Open issue on GitHub", "Create issue worktree", "Back"]
        elif kind == "TAGS": actions = ["Inspect tag", "Open tag on GitHub", "Create detached worktree", "Back"]
        else: actions = ["Inspect remote branch", "Open branch on GitHub", "Fetch remote", "Back"]
        action = self.modal(f"{source.upper()} ACTIONS", actions)
        if action and action != "Back":
            # run_external() slices row[2:], and source rows are [display, ...data].
            # Pad two leading cells so bash receives the data fields as fields[0..].
            self.run_external(action, ["", ""] + row[1:], "SOURCES")

    def choose_category(self):
        value = self.modal("BRANCH CATEGORY", CATEGORIES)
        if value:
            self.branch_category = CATEGORIES.index(value)
            self.cursors[3] = 0
            self.refresh()
            self.set_status(f"Showing {value.lower()} branches.")

    def row_actions(self, row: list[str]):
        tab = TABS[self.current_tab]
        if tab == "STATUS":
            action = self.modal("STATUS ACTION", ["Review inline", "Review side-by-side", "Open file", "Back"])
            if action and action != "Back": self.run_external(action, row)
        elif tab == "HISTORY":
            actions = ["Review commit", "Review side-by-side", "Create detached worktree from commit", "Create branch from commit", "Copy full SHA", "Open commit on GitHub", "Back"]
            action = self.modal("COMMIT ACTIONS", actions)
            if action and action != "Back": self.run_external(action, row)
        elif tab == "WORKTREES":
            action = self.modal("WORKTREE ACTIONS", ["Open", "Open shell", "Compare", "Move", "Rename", "Remove", "Back"])
            if action and action != "Back": self.run_external(action, row)
        else:
            category = CATEGORIES[self.branch_category]
            if category == "DELETED HISTORY": choices = ["Inspect history", "Restore branch", "Create detached worktree", "Open GitHub", "Back"]
            elif category == "REMOTE": choices = ["Inspect history", "Checkout local branch", "Create worktree", "Back"]
            else: choices = ["Inspect history", "Open GitHub", "Switch", "Create worktree", "Rename", "Delete", "Back"]
            action = self.modal("BRANCH ACTIONS", choices)
            if not action or action == "Back": return
            if action == "Inspect history":
                self.selected_ref = row[8] if category == "DELETED HISTORY" and len(row) > 8 else row[2]
                self.current_tab = 1; self.cursors[1] = 0; self.refresh()
                return
            self.run_external(action, row)

    def run(self):
        self.screen.keypad(True); curses.curs_set(0); self.screen.timeout(250)
        while True:
            self.render()
            key = self.screen.getch()
            if key == -1: continue
            if key == curses.KEY_RESIZE: continue
            if key in (ord('q'), ord('Q')): return
            if key == 27:
                if self.search[self.current_tab]:
                    self.search[self.current_tab] = ""
                elif self.current_tab == 3 and self.focus_category:
                    self.focus_category = False
                else:
                    self.set_status("Already at the main view. Press q to quit.")
                continue
            if key in (curses.KEY_LEFT, ord('h')):
                self.current_tab = (self.current_tab - 1) % 4; self.focus_category = False
            elif key in (curses.KEY_RIGHT, ord('l')):
                self.current_tab = (self.current_tab + 1) % 4; self.focus_category = False
            elif key in map(ord, "1234"):
                self.current_tab = int(chr(key)) - 1; self.focus_category = False
            elif key in (curses.KEY_UP, ord('k')):
                if self.current_tab == 3 and self.focus_category: self.branch_category = (self.branch_category - 1) % len(CATEGORIES); self.refresh()
                else: self.cursors[self.current_tab] = max(0, self.cursors[self.current_tab] - 1)
            elif key in (curses.KEY_DOWN, ord('j')):
                if self.current_tab == 3 and self.focus_category: self.branch_category = (self.branch_category + 1) % len(CATEGORIES); self.refresh()
                else: self.cursors[self.current_tab] = min(max(0, len(self.filtered()) - 1), self.cursors[self.current_tab] + 1)
            elif key == 9 and self.current_tab == 3: self.focus_category = not self.focus_category
            elif key in (ord('f'), ord('['), ord(']')) and self.current_tab == 3:
                delta = -1 if key == ord('[') else 1
                self.branch_category = (self.branch_category + delta) % len(CATEGORIES); self.cursors[3] = 0; self.refresh()
            elif key == ord('/'):
                query = self.input_modal("Search this tab")
                self.search[self.current_tab] = query; self.cursors[self.current_tab] = 0
            elif key in (ord('r'), ord('R')):
                self.refresh(); self.set_status("Repository data refreshed.")
            elif key == ord('?'): self.help()
            elif key == ord('y') and self.current_tab == 1:
                row = self.selected_row()
                if row: self.run_external("Copy full SHA", row)
            elif key == ord('o') and self.current_tab == 0:
                row = self.selected_row()
                if row: self.run_external("Open file", row)
            elif key == ord('d') and self.current_tab in (0, 1):
                row = self.selected_row()
                if row: self.run_external("Review side-by-side", row)
            elif key == ord('c') and self.current_tab == 2:
                row = self.selected_row()
                if row: self.run_external("Compare", row)
            elif key == ord('s'):
                self.source_browser()
            elif key in (10, 13, curses.KEY_ENTER):
                row = self.selected_row()
                if row:
                    if self.current_tab == 0: self.run_external("Review inline", row)
                    else: self.row_actions(row)
            elif key == ord('a') and self.current_tab == 2:
                row = self.selected_row()
                if row: self.row_actions(row)


def main():
    if len(sys.argv) < 4:
        print("Usage: tui.py REPOSITORY GITHR_BIN PREVIEW_SCRIPT [TAB] [BRANCH]", file=sys.stderr)
        return 2
    root, cli, preview = sys.argv[1:4]
    initial = sys.argv[4] if len(sys.argv) > 4 else "STATUS"
    branch = sys.argv[5] if len(sys.argv) > 5 else ""
    app = None
    def wrapped(stdscr):
        nonlocal app
        app = GithrApp(stdscr, root, cli, preview, initial, branch)
        app.run()
    try:
        curses.wrapper(wrapped)
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
