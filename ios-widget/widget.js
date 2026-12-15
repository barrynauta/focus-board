// Focus Board as an iPhone widget: your todo boards as an Eisenhower matrix, with Done on each task. See README.md.
{ const call = connector.call, json = t => { try { const x = typeof t === "string" ? JSON.parse(t) : t; return typeof x === "object" ? x : null; } catch {} }, inner = d => (d && Object.keys(d).join() === "result" ? json(d.result) : null); connector.call = async (tool, input) => { const r = await call(tool, input), d = inner(r.data) ?? json(r.text) ?? (r.text[0] === "{" ? json("[" + r.text.replace(/\}\s*\n\{/g, "},{") + "]") : null) ?? r.data; return { text: r.text, data: d?.result === null && Object.keys(d).length === 1 ? null : inner(d) ?? d }; }; }

const FULL = { maxWidth: "infinity", maxHeight: "infinity" };
const system = ({ ground = { light: "#FFFFFF", dark: "#1F1F1F" }, well = { light: "#F4F4F4", dark: "#2C2C2C" }, ink = { light: "#1A1A1A", dark: "#EFEFEF" }, gray = { light: "#1A1A1AB3", dark: "#EFEFEFB3" }, accent = ink, muted = { light: "#1A1A1A9E", dark: "#EFEFEF8C" } } = {}) => {
  const t = (s, font, weight, o = {}) => Text(String(s), { font, weight, color: ink, lineLimit: 1, ...o }), pill = (label, color, { icon, font = 15, ...o }) => HStack({ spacing: 6, clip: "capsule", ...o }, icon ? Icon(icon, { font: 17, weight: "semibold", color }) : null, t(label, font, "semibold", { color, padding: { trailing: icon ? 4 : 0 } }));
  return { ground, well, ink, gray, accent, muted, t, second: (s, font = 15, o = {}) => t(s, font, "regular", { color: gray, ...o }),
    main: (label, action, args, o = {}) => Button({ action, args }, pill(label, ground, { height: 40, padding: { horizontal: 16 }, background: ink, ...o })),
    quiet: (label, action, args, o = {}) => Button({ action, args }, pill(label, ink, { height: 32, padding: { horizontal: 12 }, border: { color: { color: ink, opacity: 0.2 }, width: 1 }, ...o })),
    round: (icon, label, action, args, o = {}) => Button({ action, args }, Icon(icon, { label, font: 17, color: gray, width: 32, height: 32, ...o })),
    hero: (label, value, font = 34, o = {}) => VStack({ align: "leading", spacing: 2 }, t(label, 15, "regular", { color: gray }), t(value, font, "bold", { contentTransition: "numericText", accentable: true, ...o })),
    root: { containerBackground: { linear: [ground, ground] }, tint: accent, color: ink, lineGap: 3, padding: 4, ...FULL } }; };
const DAY = 86400000;
const dayAt = (year, month, day) => Date.UTC(year, month - 1, day) / DAY;
const FORMATS = new Map(), formatOf = (locale, options) => { const key = locale + JSON.stringify(options); if (!FORMATS.has(key)) FORMATS.set(key, new Intl.DateTimeFormat(locale, options)); return FORMATS.get(key); };
const dayOf = (when, zone) => {
  if (typeof when === "string" && /^\d{4}-\d{2}-\d{2}([T ][\d:.]+)?$/.test(when)) return dayAt(+when.slice(0, 4), +when.slice(5, 7), +when.slice(8, 10));
  if (typeof when === "number" && Math.abs(when) < 1e7) return when;
  const date = new Date(typeof when === "number" && when >= 1e9 && when < 4e9 ? when * 1000 : when ?? NaN), p = {};
  if (isNaN(date)) return NaN;
  for (const { type, value } of formatOf("en-US", { timeZone: zone, year: "numeric", month: "numeric", day: "numeric" }).formatToParts(date)) p[type] = +value;
  return dayAt(p.year, p.month, p.day);
};
const partsOf = day => { const d = new Date(day * DAY); return { year: d.getUTCFullYear(), month: d.getUTCMonth() + 1, n: d.getUTCDate(), weekday: d.getUTCDay() }; };
const sayDay = (day, locale, options = { weekday: "short", month: "short", day: "numeric" }) => formatOf(locale, { ...options, timeZone: "UTC" }).format(new Date(day * DAY));
const count = (n, one, many = one + "s") => n + " " + (+n === 1 ? one : many);

const read = async (ctx, tool, input) => { const s = ctx.state; if (s.byTap && !ctx.isTap) return null; if (s.tapUntil > ctx.now) input = s.tapInput; try { const r = await connector.call(tool, input); if (s.tapInput && !s.tapUntil) s.byTap = s.tapInput = null; s.tapUntil = 0; return s.byTap && !r.text && !r.data ? null : r; } catch (e) { if (e.confirm) { s.tapUntil = ctx.now + 20000; s.tapInput = input; } else if (!e.message.endsWith("only in an action, after a tap")) throw e; s.byTap = true; return null; } };

const { gray, well, ink, ground, t, second, hero, round, quiet, root } = system();
const RED = { light: "#C4281C", dark: "#FF9C8A" };
// Your boards: the keys that the todo_boards tool sends, and a short name for each. "all" merges them. 6 boards and "All" fit the picker.
// The widget opens with "work": change board: "work" in initialState to another key if you like.
const BOARDS = [["all", "All"], ["work", "Work"], ["personal", "Personal"], ["home", "Home"], ["sport", "Sport"], ["ideas", "Ideas"], ["reading", "Reading"]];
const boardName = b => (BOARDS.find(([k]) => k === b) || BOARDS[1])[1];
const EVERY = 30, LATE = (EVERY - 1) * 60000, KEEP = 40, LEFT = { maxWidth: "infinity", frameAlign: "leading" }, P = { privacy: true };
const QS = [["urgent", "Urgent"], ["important", "Important"], ["followup", "Follow-up"], ["low", "Low"]];
const HEADS = { urgent: "urgent", important: "important", "follow-up": "followup", followup: "followup", "low priority": "low", low: "low", unsorted: "low", untagged: "low" };
const SHORT = { urgent: "Urgent", important: "Import.", followup: "Follow", low: "Low" };
const ICON = { urgent: "fire", important: "star", followup: "clock", low: "arrow-down" };
const LABEL = { urgent: ["Urgent", "Urgent, shown"], important: ["Important", "Important, shown"], followup: ["Follow-up", "Follow-up, shown"], low: ["Low", "Low, shown"] };
const MONTHS = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];

// "Tue 15 Dec: text (added 14 Dec 2026 via phone)", "Mon 18 Jan 2027: text" or plain text. A date with no year takes the year nearest to today.
const DATE = /^(?:mon|tue|wed|thu|fri|sat|sun)\w*\s+(\d{1,2})\s+([a-z]{3})\w*(?:\s+(\d{4}))?\s*(?:\([^)]*\))?\s*(?::\s*|$)/i;
const BODY = 420;
const parseItem = (raw, today, cap = BODY) => {
  let text = String(raw).trim(), added = "";
  const am = /\s*\(added ([^)]*?)(?: via [^)]*)?\)/i.exec(text); if (am) { added = am[1].trim(); text = text.replace(am[0], "").trim(); }
  text = text.replace(/\s*#(urgent|important|followup|low)\b/gi, "").replace(/\s*\(due \d{4}-\d{2}-\d{2}\)/i, "").trim();
  const m = DATE.exec(text), mon = m ? MONTHS.indexOf(m[2].toLowerCase()) : -1;
  let due = NaN, rest = text;
  if (m && mon >= 0) { const y0 = partsOf(today).year; rest = text.slice(m[0].length).trim();
    if (m[3]) due = dayAt(+m[3], mon + 1, +m[1]);
    else for (const y of [y0 - 1, y0, y0 + 1]) { const d = dayAt(y, mon + 1, +m[1]); if (isNaN(due) || Math.abs(d - today) < Math.abs(due - today)) due = d; } }
  if (!rest) rest = text;
  const name = rest.split(/ \(| — see |; /)[0].trim() || rest;
  let body = rest.replace(/https?:\/\/\S+/g, "(link)");
  if (body.length > cap) body = body.slice(0, body.lastIndexOf(" ", cap)) + " …";
  const match = rest.length > 60 ? rest.slice(0, rest.lastIndexOf(" ", 60)) : rest;
  return { name: name.slice(0, 200), body: body === name ? "" : body, due, added, match };
};

// todo_boards gives every board: { boards: [{ key, buckets: { urgent: [text], ... } }] }. "all" merges them, with shorter texts so the state stays small.
const rowsOf = (r, board, today) => {
  const d = r.data; if (!d || !Array.isArray(d.boards)) throw new Error("todo_boards gave another shape");
  const keys = board === "all" ? BOARDS.slice(1).map(([k]) => k) : [board], cap = board === "all" ? 160 : BODY, out = [];
  if (board !== "all" && !d.boards.some(x => x && x.key === board)) throw new Error("todo_boards has no board " + board);
  for (const b of d.boards) { if (!b || !keys.includes(b.key)) continue; const seen = {}, mine = [];
    for (const [head, items] of Object.entries(b.buckets || {})) { const q = HEADS[head.toLowerCase()]; if (!q || !Array.isArray(items)) continue;
      for (const raw of items) if (typeof raw === "string" && raw.trim()) mine.push({ q, b: b.key, ...parseItem(raw, today, cap) }); }
    for (const x of mine) seen[x.match] = (seen[x.match] || 0) + 1;
    mine.forEach((x, i) => out.push({ id: x.b + ":" + x.q + i, q: x.q, b: x.b, name: x.name, body: x.body, added: x.added, match: x.match, due: isNaN(x.due) ? null : x.due, one: seen[x.match] === 1 })); }
  // Weeks late sort last; days late, then the next dates, then undated.
  const rank = x => x.due == null ? 1e6 : x.due < today - 14 ? 2e6 + x.due : x.due;
  return out.sort((a, b) => rank(a) - rank(b));
};

widget = {
  layout: 2,
  initialState: { tasks: [], totals: null, q: "urgent", board: "work", choosing: false, open: null, at: 0, armed: null, byTap: null, tapUntil: 0, tapInput: null }, refreshMinutes: EVERY,
  leftOut: { small: ["pick", "board", "boards", "open", "close"], medium: ["pick", "open", "close"] },
  async load(ctx) {
    const s = ctx.state, r = await read(ctx, "todo_boards", {}); if (!r) return;
    const today = dayOf(ctx.now, ctx.timeZone), all = rowsOf(r, s.board, today);
    if (s.open && !all.some(x => x.id === s.open)) s.open = null;
    const cut = {}, keep = s.board === "all" ? 25 : KEEP; s.tasks = all.filter(x => (cut[x.q] = (cut[x.q] || 0) + 1) <= keep); s.totals = cut; s.at = ctx.now;
    // A quadrant with nothing in it gives way to the first one that has tasks.
    if (!s.tasks.some(x => x.q === s.q)) s.q = (QS.find(([k]) => s.tasks.some(x => x.q === k)) || QS[0])[0];
  },
  timeline(ctx) { const s = ctx.state; return [s.armed?.until, s.tapUntil, ctx.loadError && s.at + LATE + 1000, new Date(ctx.now).setHours(24, 0, 1)].filter(x => x > ctx.now).sort((x, y) => x - y).map(at => ({ at, state: { armed: null } })); },
  actions: {
    async refresh(ctx) { ctx.isTap = true; return widget.load(ctx); },
    // Next board: its tasks load at once.
    async open(ctx, a) { if (ctx.state.tasks.some(x => x.id === a?.id)) { ctx.state.open = a.id; ctx.state.choosing = false; } },
    async close(ctx) { ctx.state.open = null; },
    async boards(ctx) { ctx.state.choosing = !ctx.state.choosing; },
    async board(ctx, a) { const s = ctx.state; s.choosing = false;
      if (!BOARDS.some(([k]) => k === a?.b) || a.b === s.board) return;
      s.board = a.b; s.tasks = []; s.at = 0; s.armed = null; s.open = null; ctx.isTap = true; return widget.load(ctx); },
    async pick(ctx, a) { if (QS.some(([k]) => k === a.q)) ctx.state.q = a.q; },
    // The first call can send nothing and throw with confirm: true.
    async done(ctx, a) { const s = ctx.state, x = s.tasks.find(y => y.id === a.id);
      if (!x || !x.one) return;
      try { await connector.call("complete_todo", { board: x.b || s.board, match: x.match }); } catch (e) { if (!e.confirm) throw e; s.armed = { id: a.id, until: ctx.now + 20000 }; return; }
      s.tasks = s.tasks.filter(y => y.id !== a.id); s.armed = null; if (s.open === a.id) s.open = null;
    },
  },
  render(ctx) {
    const f = ctx.family, s = ctx.state, small = f === "small", medium = f === "medium", xl = f === "extraLarge", big = f === "large" || xl;
    const bName = boardName(s.board), switcher = (o = {}) => quiet(bName, "boards", {}, { font: 13, height: 32, width: 96, padding: 0, ...o });
    const today = dayOf(ctx.now, ctx.timeZone), qName = (QS.find(([k]) => k === s.q) || QS[0])[1];
    const big0 = f === "large" || f === "extraLarge", list = big0 ? s.tasks.filter(x => x.q === s.q) : QS.flatMap(([k]) => s.tasks.filter(x => x.q === k)), stale = ctx.loadError && ctx.now - s.at > LATE;
    const again = o => round("arrow-clockwise", "Refresh", "refresh", {}, o);
    const tapping = s.tapUntil > ctx.now, asks = tapping || (s.byTap && !s.at);
    const loadKey = o => asks ? (quiet(tapping ? "Tap again" : "Load", "refresh", {}, { font: 13, height: 32, ...o })) : again(o);
    const age = s.at && (s.byTap || stale) ? HStack({ spacing: 4 }, second("Loaded", 13, { fixedSize: true }), Text({ date: s.at, style: "relative", font: 13, color: gray, lineLimit: 1 })) : null;
    const size = 13;
    const left = x => x.due == null ? NaN : x.due - today;
    const when = x => { const n = left(x); return isNaN(n) ? "No date" : n < 0 ? (small ? "Late" : count(-n, "day") + " late") : !n ? "Today" : n === 1 && !small ? "Tomorrow" : sayDay(x.due, ctx.locale, small ? { weekday: "short" } : { weekday: "short", month: "short", day: "numeric" }); };
    const due = (x, o) => (small ? z => HStack({ spacing: 4, ...LEFT }, z, Icon(ICON[x.q], { font: 17, color: gray, label: LABEL[x.q][0] }), Spacer({ minLength: 0 })) : z => z)(second((medium ? (s.board === "all" ? boardName(x.b) : SHORT[x.q]) + " · " : "") + when(x), size, { ...P, color: left(x) < 0 ? RED : gray, ...o }));
    const key = x => { const on = s.armed?.id === x.id && s.armed.until > ctx.now;
      return small ? Button({ action: "done", args: { id: x.id }, hidden: !x.one }, Icon(on ? "arrow-clockwise" : "check", { font: 17, weight: "bold", color: ink, width: 32, height: 32, border: { color: { color: ink, opacity: 0.2 }, width: 1 }, cornerRadius: 16, label: on ? "Tap again" : "Done" }))
        : quiet(on ? "Tap again" : "Done", "done", { id: x.id }, { width: big ? 96 : 84, height: 32, padding: 0, font: size, hidden: !x.one }); };
    const title = (x, lines = 1) => t(x.name, size, "semibold", { ...P, lineLimit: lines, textAlign: "leading", ...LEFT });

    // Quadrant tiles: the 4 quadrants of the matrix in 1 row, the chosen one solid.
    const tile = ([k]) => { const n = s.totals?.[k] ?? s.tasks.filter(x => x.q === k).length, on = k === s.q, late = k === "urgent" && n > 0 && !on, c = on ? ground : late ? RED : ink;
      return Button({ action: "pick", args: { q: k } }, HStack({ spacing: 4, padding: { horizontal: 8 }, height: 32, background: on ? ink : well, cornerRadius: 10, maxWidth: "infinity" },
        Icon(ICON[k], { font: 17, color: c, style: on ? "fill" : undefined, label: on ? LABEL[k][1] : LABEL[k][0] }), t(String(n), 15, "bold", { color: c, fixedSize: true, padding: { trailing: 4 }, contentTransition: "numericText", accentable: true }))); };
    const tiles = HStack({ spacing: 6, height: 32 }, QS.map(tile), asks ? null : again());

    // The week ahead, all quadrants: a new block for extra large.
    const week = () => { const days = Array.from({ length: 7 }, (_, i) => today + i), ns = days.map(d => s.tasks.filter(x => x.due === d).length), top = Math.max(1, ...ns), late = s.tasks.filter(x => x.due != null && x.due < today).length;
      return VStack({ align: "leading", spacing: 8, height: 96, ...LEFT },
        HStack({ spacing: 6, ...LEFT }, t("Next 7 days", 15, "semibold", { fixedSize: true }), Spacer(), t(count(late, "task") + " late", 13, "regular", { color: late ? RED : gray, fixedSize: true })),
        HStack({ align: "bottom", spacing: 8, ...LEFT }, days.map((d, i) => VStack({ spacing: 4, maxWidth: "infinity" },
          ZStack({ align: "bottom", height: 36 }, Capsule({ fill: ns[i] ? ink : { color: ink, opacity: 0.18 }, width: 14, height: Math.max(14, ns[i] / top * 36) })),
          second(sayDay(d, ctx.locale, { weekday: "short" }), 13, { color: i ? gray : ink })))));
    };

    // The board picker takes the place of the rows: all 6 boards, the shown one solid with a check. Close stands where the board button stood.
    const picker = () => { const cols = medium ? 4 : 2, n = Math.ceil(BOARDS.length / cols), avail = ctx.height - 40 - (big ? 44 : 0) - (xl ? 108 : 0);
      const bh = Math.min(72, Math.floor((avail - 40 - 8 * (n - 1) - 8) / n));
      const cell = ([k, name]) => { const on = k === s.board, c = on ? ground : ink;
        return Button({ action: "board", args: { b: k } }, HStack({ spacing: 6, height: bh, maxWidth: "infinity", background: on ? ink : well, cornerRadius: 10, border: on ? { color: ink, width: 2 } : undefined },
          on && !medium ? Icon("check", { font: 17, weight: "bold", color: c, label: "Shown" }) : null, Text(name, { font: medium ? 13 : 15, weight: "semibold", color: c, lineLimit: 1 }))); };
      const slot = () => Rectangle({ fill: "clear", height: bh, maxWidth: "infinity" });
      return VStack({ align: "leading", spacing: 8, ...FULL },
        HStack({ height: 32, spacing: 12, ...LEFT }, quiet("Close", "boards", {}, { font: 13, height: 32, width: 96, padding: 0 }), t("Choose a board", 15, "semibold", { ...LEFT })),
        VStack({ spacing: 8 }, Array.from({ length: n }, (_, r) => HStack({ spacing: 8 }, Array.from({ length: cols }, (_, c) => BOARDS[r * cols + c] ? cell(BOARDS[r * cols + c]) : slot())))), Spacer({ minLength: 0 })); };
    // The detail of 1 task, in place of the list: its whole text, when it is due and when it was added.
    const shown = big && s.open ? s.tasks.find(x => x.id === s.open) : null;
    if (shown) { const on = s.armed?.id === shown.id && s.armed.until > ctx.now;
      return VStack({ ...root, align: "leading", spacing: 12 },
        HStack({ height: 32, spacing: 12, ...LEFT }, quiet("Back", "close", {}, { font: 13, height: 32, width: 96, padding: 0 }), second(boardName(shown.b || s.board) + " · " + qName, 13, { ...LEFT })),
        t(shown.name, 17, "semibold", { ...P, lineLimit: 4, ...LEFT }),
        shown.body ? t(shown.body, 13, "regular", { ...P, lineLimit: xl ? 20 : 9, ...LEFT }) : null,
        Spacer({ minLength: 0 }),
        HStack({ spacing: 6, ...LEFT }, due(shown, { fixedSize: true }), shown.added ? second("· added " + shown.added, 13, { ...P, ...LEFT }) : Spacer()),
        Button({ action: "done", args: { id: shown.id }, hidden: !shown.one }, HStack({ height: 40, maxWidth: "infinity", background: ink, clip: "capsule" }, t(on ? "Tap again" : "Done", 15, "semibold", { color: ground })))); }

    // Small has no room for "Tap again" beside its page buttons: the button takes the widget for those 20 seconds.
    if (small && tapping) return VStack({ ...root, align: "leading", spacing: 4 }, t(bName, 15, "semibold"), second("Board", 13), Spacer(), quiet("Tap again", "refresh", {}, { font: 15, height: 36, maxWidth: "infinity" }));

    if (s.choosing && !small) return VStack({ ...root, spacing: 12 }, big ? tiles : null, xl ? week() : null, picker());

    if (!list.length) { const [bigw, note, icon] = !s.at ? (s.byTap ? ["Tap Load", bName + " tasks", "list-checks"] : ["Opening", bName + " tasks", "list-checks"]) : stale ? ["Not loaded", bName + " tasks", "cloud-slash"] : ["All clear", s.tasks.length ? qName + " tasks" : bName + " board", "check-circle"];
      const head = HStack({ align: "top", maxWidth: "infinity", spacing: 8 }, small ? Icon(icon, { font: 20, color: gray, width: 36, height: 36, frameAlign: "leading" }) : switcher(), Spacer(), loadKey({ frameAlign: "topTrailing" }));
      return VStack({ ...root, align: "leading", spacing: 12 }, big ? tiles : head, xl ? week() : null, big ? HStack({ spacing: 8, height: 32 }, switcher(), Spacer(), asks ? loadKey() : null) : null, Spacer(), hero(note, bigw, small ? 17 : 28), age); }

    // A row: the title over its date and Done. Large has no Header: the tiles name the quadrant and its count.
    const room = ctx.height - 40 - (big ? 44 + 32 : 32) - (xl ? 108 : 0), rows = small || medium ? 1 : xl ? Math.min(5, Math.max(3, list.length)) : 4, h = Math.floor(room / rows);
    const row = x => !big ? VStack({ align: "leading", spacing: 4, height: h, ...LEFT }, title(x, 3), Spacer({ minLength: 0 }), HStack({ spacing: 6, ...LEFT }, due(x, LEFT), key(x)))
      : HStack({ spacing: 12, height: h, align: "top" }, Button({ action: "open", args: { id: x.id } }, VStack({ align: "leading", spacing: 2, height: h, ...LEFT }, title(x, h > 90 ? 4 : 2), Spacer({ minLength: 0 }))), VStack({ align: "trailing", spacing: 8, width: 96 }, due(x, { fixedSize: true, frameAlign: "trailing" }), key(x)));
    const headText = small ? t(bName, 15, "semibold", { ...LEFT }) : HStack({ spacing: 8, ...LEFT }, switcher(), Spacer({ minLength: 0 }), big && asks ? loadKey() : null);
    const corner = !asks && !small, inHead = asks || (small && s.byTap) ? loadKey() : headText;
    const all = big ? List({ id: "tasks", spacing: 0 }, Header({ height: 32 }, headText), list.map(row))
      : ZStack({ align: "topTrailing", ...FULL }, List({ id: "tasks", spacing: 0 }, Header({ height: 32, padding: { trailing: corner ? 36 : 0 } }, inHead), list.map(row)), corner ? again({ width: 36, frameAlign: "trailing" }) : null);
    return VStack({ ...root, spacing: 12 }, big ? tiles : null, xl ? week() : null, all);
  },
  lockScreen: {
    circular: ctx => { const n = ctx.state.tasks.filter(x => x.q === "urgent").length; return VStack({ spacing: 0 }, Icon("list-checks", { font: 15 }), Text(ctx.state.at ? String(n) : "-", { font: 20, weight: "bold", lineLimit: 1, minScale: 0.6 })); },
    rectangular: ctx => { const u = ctx.state.tasks.filter(x => x.q === "urgent");
      return VStack({ align: "leading", spacing: 0, maxWidth: "infinity", frameAlign: "leading" }, Text(boardName(ctx.state.board) + " tasks", { font: 15, weight: "semibold", lineLimit: 1 }),
        Text(ctx.state.at ? count(u.length, "urgent task") : "Not loaded yet", { font: 15, lineLimit: 1 }),
        Text(u[0] ? u[0].name : "Nothing urgent", { font: 15, lineLimit: 1, color: "secondary", privacy: true })); },
    inline: ctx => Text(ctx.state.at ? count(ctx.state.tasks.filter(x => x.q === "urgent").length, "urgent task") : boardName(ctx.state.board) + " tasks"),
  },
};
