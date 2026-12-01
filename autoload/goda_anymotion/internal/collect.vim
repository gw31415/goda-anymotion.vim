" Internal: the windows and the items to match on the screen.

" The default windows: those of the current tab page but floating windows
" that cannot be focused, popups and running terminals, the current one
" first. Only the current one
" in the command-line window, which cannot be left.
function! goda_anymotion#internal#collect#windows() abort
  let cur = win_getid()
  if getcmdwintype() !=# ''
    return [cur]
  endif
  let wins = filter(copy(gettabinfo(tabpagenr())[0].windows),
        \ 'v:val != cur && !s:excluded(v:val)')
  return [cur] + wins
endfunction

function! s:excluded(winid) abort
  if has('nvim')
    let config = nvim_win_get_config(a:winid)
    if get(config, 'relative', '') !=# ''
          \ && (!get(config, 'focusable', v:true) || get(config, 'hide', v:false))
      return 1
    endif
  elseif win_gettype(a:winid) ==# 'popup'
    return 1
  endif
  let buf = winbufnr(a:winid)
  if getbufvar(buf, '&buftype') ==# 'terminal'
        \ && (has('nvim') ? getbufvar(buf, 'terminal_job_pid', 0) > 0
        \                 : term_getstatus(buf) =~# 'running')
    return 1
  endif
  return 0
endfunction

" Words: runs of ASCII word characters (with "-", and with ".", "()#" as
" fuzzy-motion.vim does), and runs of other than ASCII.
let s:word_patterns = [
      \ '[0-9a-zA-Z_-]\+',
      \ '\%([0-9a-zA-Z_-]\|[.]\)\+',
      \ '\%([0-9a-zA-Z_-]\|[().#]\)\+',
      \ '[^\x00-\x7f]\+',
      \ ]

" The items of the visible lines of {winids}: one per word (unit 'word') or
" per line (unit 'line'). An item is #{text, winid, lnum, col}, col the byte
" index (1-based) of the start of text in its line.
function! goda_anymotion#internal#collect#items(winids, unit) abort
  let items = []
  for winid in a:winids
    let buf = winbufnr(winid)
    for lnum in s:visible_lines(winid)
      let line = getbufline(buf, lnum)[0]
      if lnum == s:partial
        " Only what is shown of a line cut at the bottom of the window.
        let line = strpart(line, 0, s:shown_bytes(winid, lnum, line))
      endif
      if line ==# ''
        continue
      endif
      if a:unit ==# 'line'
        call add(items, #{text: line, winid: winid, lnum: lnum, col: 1})
      else
        call s:words(items, line, winid, lnum, s:word_patterns)
      endif
    endfor
  endfor
  return items
endfunction

" The line numbers shown in {winid}: from w0 to w$, without the lines of the
" closed folds, and the line after w$ when the window shows its start (a
" wrapped line cut at the bottom, 'display' "lastline" or "truncate"), which
" is s:partial then (0 when none).
function! s:visible_lines(winid) abort
  let s:lines = []
  let s:partial = 0
  call win_execute(a:winid, 'call s:collect_lines()')
  let lines = s:lines
  unlet s:lines
  return lines
endfunction

" The bytes of {line} (line {lnum} of {winid}) shown on the screen: up to the
" last character with a screen position.
function! s:shown_bytes(winid, lnum, line) abort
  let lo = 1
  let hi = len(a:line)
  if screenpos(a:winid, a:lnum, hi).row > 0
    return hi
  endif
  " The start is shown, the end is not: the last byte shown is in [lo, hi).
  while hi - lo > 1
    let mid = (lo + hi) / 2
    if screenpos(a:winid, a:lnum, mid).row > 0
      let lo = mid
    else
      let hi = mid
    endif
  endwhile
  " To the end of the character at lo.
  return lo - 1 + len(matchstr(a:line, '\%' . lo . 'c.'))
endfunction

function! s:collect_lines() abort
  let lnum = line('w0')
  let last = line('w$')
  while lnum <= last
    let fold_end = foldclosedend(lnum)
    if fold_end > 0
      let lnum = fold_end + 1
      continue
    endif
    call add(s:lines, lnum)
    let lnum += 1
  endwhile
  " lnum: the line after w$ (after its fold).
  if lnum <= line('$') && foldclosed(lnum) < 0
        \ && screenpos(win_getid(), lnum, 1).row > 0
    call add(s:lines, lnum)
    let s:partial = lnum
  endif
endfunction

function! s:words(items, line, winid, lnum, patterns) abort
  let seen = {}
  for pat in a:patterns
    let start = 0
    while v:true
      let [m, s, e] = matchstrpos(a:line, pat, start)
      if s < 0
        break
      endif
      if e <= s
        let start = s + 1
        continue
      endif
      let key = s . ':' . e
      if !has_key(seen, key)
        let seen[key] = 1
        call add(a:items, #{text: m, winid: a:winid, lnum: a:lnum, col: s + 1})
      endif
      let start = e
    endwhile
  endfor
endfunction
