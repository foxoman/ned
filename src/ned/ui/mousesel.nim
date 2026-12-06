# ── selecting with the mouse: by characters, words or lines (a click, a double or triple click, the line numbers),
#    a drag and Shift+click going on by that unit, extend mode (a click or a tap acts as Shift+click — for terminals
#    that keep Shift+click for themselves, and for touch), Select to here, the scrolling while a drag holds at the
#    editor's edge, the middle click's paste, and vim's visual mode for what the mouse selected ──

proc unitRange(b: Buffer, p: Pos, u: SelUnit): (Pos, Pos) =
  ## the unit at `p`: the place itself (characters), the word there (words; the place itself between words), or the
  ## whole line with its line break — with the lines a fold hides when `p` is on the fold's first line (lines)
  case u
  of suChar: (p, p)
  of suWord: b.wordRangeAt(p)
  of suLine:
    let l = clamp(p.line, 0, b.lines.high)
    var last = l
    let fi = b.foldAt(l)
    if fi >= 0: last = max(last, min(b.folds[fi][1], b.lines.high))
    (Pos(line: l, col: 0),
     (if last < b.lines.high: Pos(line: last + 1, col: 0) else: Pos(line: last, col: b.lines[last].len)))

proc selKeep(b: Buffer) =
  ## remembers the selection as the mouse left it (a Shift+click goes on by its unit from it), and keeps the view
  ## where it is: the mouse is where you look, the text does not scroll after the selection's end
  selMade = (b.id, b.changeId, b.primary.anchor, b.primary.head)
  b.lastHead = b.primary.head
  b.lastChange = b.changeId
  needRender = true

proc selStart(b: Buffer, p: Pos, u: SelUnit) =
  ## a new selection by the mouse at `p`: the unit there (nothing for characters, the word, the line)
  selUnit = u
  (selFromA, selFromB) = b.unitRange(p, u)
  b.setSingle(selFromB, selFromA)
  b.selKeep()

proc selectByUnit(b: Buffer, p: Pos) =
  ## the selection from the unit it began with to the unit at `p`, whichever comes first: a drag or a Shift+click
  ## after a double click keeps whole words, after a triple click or on the line numbers whole lines
  let (ua, ue) = b.unitRange(p, selUnit)
  if ua < selFromA:
    b.cursors = @[Cursor(anchor: selFromB, head: ua, goalX: -1)]
  else:
    b.cursors = @[Cursor(anchor: selFromA, head: maxP(ue, selFromB), goalX: -1)]
  b.prim = 0
  b.normalize()
  b.selKeep()

proc selFromCursor(b: Buffer, u: SelUnit) =
  ## where a Shift+click goes on from: the selection the mouse made, by its unit, when it is still the one there;
  ## otherwise the cursor's anchor (a selection made with the keys, or none), by `u` — characters in the text, lines
  ## on the line numbers
  let same = selMade.buf == b.id and selMade.change == b.changeId and b.cursors.len == 1 and
             b.primary.anchor == selMade.anchor and b.primary.head == selMade.head
  if same and (u == suChar or selUnit == u): return
  selUnit = u
  (selFromA, selFromB) = b.unitRange(b.primary.anchor, u)

proc mouseExtendTo(b: Buffer, p: Pos, u = suChar) =
  ## Shift+click (a click with editor.extendClick's key or in extend mode, Select to here, a right click with
  ## editor.rightClick "extend"): the selection goes on from where it began to `p`, by the unit it began with — `u`
  ## (lines) on the line numbers
  b.selFromCursor(u)
  b.selectByUnit(p)

proc extendActive(): bool =
  ## clicks extend the selection without Shift: extend mode, or the emacs keymap's mark (C-SPC)
  extendMode or (cfgKeymap == "emacs" and emacsMark)

proc extendModeSet(on: bool) =
  ## turns extend mode on or off: while on, a click or a tap in the text acts as Shift+click and the keys that move
  ## the cursor extend the selection (EXTEND in the status bar); an edit, Esc, Copy or Cut end it
  extendMode = on and bufs.len > 0
  if extendMode:
    extendChange = buf().changeId
    info("Extend mode: a click or a tap extends the selection — Esc ends it")
  needRender = true

proc mouseLinesPress(p: Pos, shift: bool) =
  ## a press on a line number: selects the line (a drag goes on by lines), or with Shift (extend mode) the lines from
  ## the selection's start to this one
  let b = buf()
  if shift: b.mouseExtendTo(p, suLine)
  else: b.selStart(p, suLine)
  mouseDragging = true

proc mouseSelectTo(p: Pos, lines = false) =
  ## Select to here (the editor's and the gutter's right-click menus): from the cursor as it was before the right
  ## click to `p` — by lines from the line-number menu
  let b = buf()
  if ctxPrev.ok and not (b.primary.anchor == ctxPrev.anchor and b.primary.head == ctxPrev.head):
    b.cursors = @[Cursor(anchor: ctxPrev.anchor, head: ctxPrev.head, goalX: -1)]
    b.prim = 0
  b.mouseExtendTo(b.clampPos(p), (if lines: suLine else: suChar))
  focus = fEditor

proc vimFromMouse(b: Buffer) =
  ## vim mode: what the mouse selected is vim's visual selection — whole lines (V) when it went by lines, else
  ## characters (v), its end on its last character as visual mode has it — so y, d, c and > act on it
  if not cfgVim or not b.primary.hasSel or b.cursors.len != 1: return
  var (a, e) = b.primary.range
  let back = b.primary.head < b.primary.anchor
  if selUnit == suLine:
    let last = if e.col == 0 and e.line > a.line: e.line - 1 else: e.line
    a = Pos(line: a.line, col: 0)
    e = Pos(line: last, col: max(0, b.lines[last].len - 1))
    vimSetMode(vmVLine)
  else:
    e = if e.col > 0: Pos(line: e.line, col: prevRune(b.lines[e.line], e.col))
        elif e.line > a.line: Pos(line: e.line - 1, col: b.lines[e.line - 1].len)
        else: e
    vimSetMode(vmVisual)
  b.cursors = @[(if back: Cursor(anchor: e, head: a, goalX: -1) else: Cursor(anchor: a, head: e, goalX: -1))]
  b.prim = 0
  b.selKeep()

proc mouseSelDone() =
  ## the button let go after selecting in the editor: what was selected goes to the PRIMARY selection (a middle click
  ## pastes it) and, in vim mode, becomes visual mode
  let b = buf()
  if not b.primary.hasSel: return
  if cfgPrimary: primarySet(b.getText(b.primary.range[0], b.primary.range[1]))
  b.vimFromMouse()

proc middlePaste(x, y: int) =
  ## a middle click in the text: what was last selected with the mouse (on a Linux desktop the system's PRIMARY
  ## selection) goes in where you click, as in other Linux programs
  if not cfgPrimary: return
  let b = buf()
  let (ok, p) = editorPosAt(x, y)
  if not ok or not b.canEdit(): return
  let t = primaryGet()
  if t.len == 0: return
  focus = fEditor
  b.setSingle(p)
  b.insertText(t)
  needRender = true

# ── the scrolling while a drag holds at an edge ──

proc edgeRows(lo, hi, v, scrLo, scrHi: int): int =
  ## how far `v` is past the range lo ..< hi (negative: before it), counting the range's own first or last place as
  ## one past when the range reaches the screen's edge there (a terminal does not tell of a pointer outside it)
  if v < lo: return v - lo
  if v >= hi: return v - hi + 1
  if lo <= scrLo and v == lo: return -1
  if hi >= scrHi and v == hi - 1: return 1
  0

proc edgeStep(d: int): int =
  ## the rows (or columns) to scroll now for a pointer `d` past the edge: faster the further out — about 12 rows a
  ## second just past it, 100 four rows out — with what is owed carried to the next step
  if d == 0:
    edgeAcc = 0.0
    edgeAt = getMonoTime()
    return 0
  let rate = [12.0, 25.0, 50.0, 100.0][min(abs(d), 4) - 1]
  edgeAcc += rate * float(min(250, msSince(edgeAt))) / 1000.0
  edgeAt = getMonoTime()
  let n = int(edgeAcc)
  edgeAcc -= float(n)
  if d < 0: -n else: n

proc edgeWanted(): bool =
  ## a drag that selects is going on (the pointer moved since the press — a click held still never scrolls): the main
  ## loop wakes for the next step of the scrolling at an edge
  pressLeft and pressMoved and (mouseDragging or boxAnchor.line >= 0 or termSelecting) and mouseY >= 0

proc edgeTick(drag: proc(x, y: int, scroll: bool)) =
  ## a step of the scrolling while a selection is dragged with the pointer at or past the editor's edge — also when
  ## it holds still, where a terminal sends nothing — then the selection's end at the pointer, kept inside the text;
  ## sideways too when lines are not wrapped (the pointer over the gutter, or past the right side)
  if not edgeWanted() or termSelecting or bufs.len == 0: return
  let (ex, ey, ew, eh) = editorRect
  let b = buf()
  let dy = edgeRows(ey, ey + eh, mouseY, 0, scrH)
  var dx = 0
  if not cfgWrap:
    if mouseX < ex + gutterW and b.leftCol > 0: dx = -1
    else: dx = max(0, edgeRows(ex, ex + ew, mouseX, 0, scrW))
  if dy == 0 and dx == 0:
    discard edgeStep(0)
    return
  let n = edgeStep(if dy != 0: dy else: dx)
  if n == 0: return
  if dy != 0: b.scrollBy(n)
  else: b.leftCol = max(0, b.leftCol + n)
  drag(mouseX, mouseY, false)

proc termEdgeTick() =
  ## a step of the scrolling while a selection in the terminal is dragged with the pointer at or past its top or
  ## bottom — also when it holds still — and the selection's end at the pointer
  let t = curTermObj()
  if t == nil: return
  let (_, y0, _, h) = termRect
  let n = edgeStep(edgeRows(y0, y0 + h, mouseY, 0, scrH))
  if n == 0: return
  termScroll(-n)                               # (up into the scrollback above the terminal, back down below it)
  termDragTo(mouseX, mouseY, false)
