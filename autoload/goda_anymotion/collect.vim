" Collect the items to match from the windows on the screen.

" The windows to jump to: those of the current tab page, but floating
" windows, popups and running terminals; or only the current one.
function! goda_anymotion#collect#windows(opts) abort
  if a:opts.windows ==# 'current'
    return [win_getid()]
  endif
  let wins = []
  for winid in gettabinfo(tabpagenr())[0].windows
    if s:excluded(winid)
      continue
    endif
    call add(wins, winid)
  endfor
  " The current window first.
  let cur = win_getid()
  return [cur] + filter(wins, 'v:val != cur')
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

" The items of the visible lines of the windows: one per word (unit 'word')
" or per line (unit 'line'). An item is #{idx, text, winid, lnum, col}, col
" the byte index (1-based) of the start of text in its line.
function! goda_anymotion#collect#items(opts, unit) abort
  let items = []
  for winid in goda_anymotion#collect#windows(a:opts)
    let buf = winbufnr(winid)
    for lnum in s:visible_lines(winid)
      let line = getbufline(buf, lnum)[0]
      if line ==# ''
        continue
      endif
      if a:unit ==# 'line'
        call add(items, #{text: line, winid: winid, lnum: lnum, col: 1})
      else
        call s:words(items, line, winid, lnum, a:opts.word_patterns)
      endif
    endfor
  endfor
  for i in range(len(items))
    let items[i].idx = i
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
