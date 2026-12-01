" Internal: targets, the positions to jump to, made from the result of an engine.
" A target is #{key, winid, lnum, col, score, row, scol, hl, label}: col the
" byte index (1-based) in the line, row/scol its screen position, hl the
" ranges to highlight [[col, len], ...] (bytes).

" The targets of the result [matched, positions, scores] of an engine.
function! goda_anymotion#internal#target#from_matches(result, unit) abort
  let [matched, positions, scores] = a:result
  let by_key = {}
  for i in range(len(matched))
    let item = matched[i]
    let runs = s:runs(item.text, positions[i])
    if empty(runs)
      continue
    endif
    if a:unit ==# 'line'
      for run in runs
        call s:add(by_key, item, item.col + run[0], [[item.col + run[0], run[1]]], scores[i])
      endfor
    else
      let hl = map(runs, '[item.col + v:val[0], v:val[1]]')
      call s:add(by_key, item, item.col, hl, scores[i])
    endif
  endfor
  return s:visible(values(by_key))
endfunction

function! s:add(by_key, item, col, hl, score) abort
  let key = a:item.winid . ':' . a:item.lnum . ':' . a:col
  let old = get(a:by_key, key, {})
  if !empty(old) && old.score >= a:score
    call extend(old.hl, a:hl)
    return
  endif
  let a:by_key[key] = #{
        \ key: key,
        \ winid: a:item.winid,
        \ lnum: a:item.lnum,
        \ col: a:col,
        \ score: a:score,
        \ hl: empty(old) ? a:hl : a:hl + old.hl,
        \ label: '',
        \ }
endfunction

" The matched characters {positions} (0-based character indexes of {text})
" as runs of bytes [[start, len], ...], start a 0-based byte index.
function! s:runs(text, positions) abort
  let runs = []
  let prev = -2
  for p in sort(copy(a:positions), 'n')
    let start = byteidx(a:text, p)
    let end = byteidx(a:text, p + 1)
    if start < 0
      continue
    endif
    if end < 0
      let end = len(a:text)
    endif
    if p == prev + 1 && !empty(runs)
      let runs[-1][1] = end - runs[-1][0]
    else
      call add(runs, [start, end - start])
    endif
    let prev = p
  endfor
  return runs
endfunction

" The targets shown on the screen, with their screen position: not those
" scrolled out horizontally, cut at the end of the window, concealed, or
" under a floating window.
function! s:visible(targets) abort
  let result = []
  let conceal = {}
  let floats = s:floats()
  for t in a:targets
    let pos = screenpos(t.winid, t.lnum, t.col)
    if pos.row == 0 || s:covered(floats, t.winid, pos.row, pos.col)
      continue
    endif
    if !has_key(conceal, t.winid)
      let conceal[t.winid] = getwinvar(t.winid, '&conceallevel') > 0
    endif
    if conceal[t.winid] && s:concealed(t)
      continue
    endif
    let t.row = pos.row
    let t.scol = pos.col
    call add(result, t)
  endfor
  return result
endfunction

" The floating windows of the tab page shown (Neovim): #{winid, zindex, top,
" left, bottom, right}, the screen cells they take with their border.
function! s:floats() abort
  if !has('nvim')
    return []
  endif
  let floats = []
  for winid in gettabinfo(tabpagenr())[0].windows
    let config = nvim_win_get_config(winid)
    if get(config, 'relative', '') ==# '' || get(config, 'hide', v:false)
      continue
    endif
    let [top, left] = win_screenpos(winid)
    let border = !empty(get(config, 'border', [])) && get(config, 'border', '') isnot# 'none'
    call add(floats, #{winid: winid, zindex: get(config, 'zindex', 50),
          \ top: top - border, left: left - border,
          \ bottom: top + winheight(winid) - 1 + border,
          \ right: left + winwidth(winid) - 1 + border})
  endfor
  return floats
endfunction

" The cell (row, col) of {winid} is under a floating window above it.
function! s:covered(floats, winid, row, col) abort
  let z = 0
  for f in a:floats
    if f.winid == a:winid
      let z = f.zindex
    endif
  endfor
  for f in a:floats
    if f.winid != a:winid && f.zindex >= z
          \ && a:row >= f.top && a:row <= f.bottom
          \ && a:col >= f.left && a:col <= f.right
      return 1
    endif
  endfor
  return 0
endfunction

function! s:concealed(t) abort
  let s:result = 0
  call win_execute(a:t.winid, printf('let s:result = synconcealed(%d, %d)[0]', a:t.lnum, a:t.col))
  return s:result
endfunction

" Sort {targets} by score, then by distance from {origin} (#{winid, pos} of
" the cursor).
function! goda_anymotion#internal#target#sort(targets, origin) abort
  let o = screenpos(a:origin.winid, a:origin.pos[1], a:origin.pos[2])
  for t in a:targets
    let dr = t.row - o.row
    let dc = t.scol - o.col
    " Lines count more than columns; the window of the cursor comes first.
    let t.distance = dr * dr * 16 + dc * dc
          \ + (t.winid == a:origin.winid ? 0 : 1000000000)
  endfor
  return sort(a:targets, {a, b -> a.score != b.score
        \ ? (a.score < b.score ? 1 : -1) : a.distance - b.distance})
endfunction

" Give the first len({labels}) targets a label each; the others are dropped.
" A target keeps the label it had before ({state}.labels: key -> label) so
" that labels do not move while the query grows.
function! goda_anymotion#internal#target#label(targets, labels, state) abort
  let targets = a:targets[: len(a:labels) - 1]
  let used = {}
  let new = {}
  for t in targets
    let old = get(a:state.labels, t.key, '')
    if old !=# '' && !has_key(used, old)
      let t.label = old
      let used[old] = 1
    endif
  endfor
  let free = filter(split(a:labels, '\zs'), '!has_key(used, v:val)')
  for t in targets
    if t.label ==# ''
      let t.label = remove(free, 0)
    endif
    let new[t.key] = t.label
  endfor
  let a:state.labels = new
  return targets
endfunction
