" Internal: the windows and the items to match on the screen.

" The default windows: those of the current tab page but floating windows,
" popups and running terminals, the current one first. Only the current one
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
    if get(config, 'relative', '') !=# '' || !get(config, 'focusable', v:true)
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
" closed folds.
function! s:visible_lines(winid) abort
  let s:lines = []
  call win_execute(a:winid, 'call s:collect_lines()')
  let lines = s:lines
  unlet s:lines
  return lines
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
