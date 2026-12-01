" Internal: drawing, the backdrop and the matched characters with window-local matches
" (matchadd(), both editors), the labels with overlay extmarks (Neovim) or
" popups (Vim).

let s:backdrop_priority = 10
let s:match_priority = 20

function! goda_anymotion#internal#render#open(wins) abort
  let r = #{wins: a:wins, backdrop: [], matches: [], popups: [], ns: {}}
  for winid in a:wins
    call add(r.backdrop, [winid, matchadd('GodaAnymotionBackdrop', '.*',
          \ s:backdrop_priority, -1, #{window: winid})])
    if has('nvim')
      let ns = nvim_create_namespace('goda_anymotion.' . winid)
      " Without it, a buffer shown in two windows shows the labels in both.
      call nvim__ns_set(ns, #{wins: [winid]})
      let r.ns[winid] = ns
    endif
  endfor
  return r
endfunction

function! goda_anymotion#internal#render#draw(r, targets) abort
  call s:clear_matches(a:r)
  let by_win = {}
  for t in a:targets
    if !has_key(by_win, t.winid)
      let by_win[t.winid] = []
    endif
    for [col, len] in t.hl
      call add(by_win[t.winid], [t.lnum, col, len])
    endfor
  endfor
  for [winid, pos] in items(by_win)
    let winid = str2nr(winid)
    " matchaddpos() takes at most 8 positions in older versions.
    for i in range(0, len(pos) - 1, 8)
      call add(a:r.matches, [winid, matchaddpos('GodaAnymotionMatch',
            \ pos[i : i + 7], s:match_priority, -1, #{window: winid})])
    endfor
  endfor
  if has('nvim')
    call s:nvim_labels(a:r, a:targets)
  else
    call s:vim_labels(a:r, a:targets)
  endif
endfunction

function! goda_anymotion#internal#render#close(r) abort
  call s:clear_matches(a:r)
  for [winid, id] in a:r.backdrop
    call s:matchdelete(id, winid)
  endfor
  let a:r.backdrop = []
  if has('nvim')
    call s:nvim_clear(a:r)
  else
    for id in a:r.popups
      call popup_close(id)
    endfor
    let a:r.popups = []
  endif
endfunction

function! s:clear_matches(r) abort
  for [winid, id] in a:r.matches
    call s:matchdelete(id, winid)
  endfor
  let a:r.matches = []
endfunction

function! s:matchdelete(id, winid) abort
  try
    call matchdelete(a:id, a:winid)
  catch
    " The window was closed meanwhile.
  endtry
endfunction

" The text of the label of {t}: padded to the width of the character under it.
function! s:label_text(t) abort
  let line = getbufline(winbufnr(a:t.winid), a:t.lnum)
  let char = empty(line) ? '' : matchstr(line[0], '\%' . a:t.col . 'c.')
  let width = char ==# "\t" ? 1 : strdisplaywidth(char)
  return a:t.label . repeat(' ', max([width - 1, 0]))
endfunction

function! s:nvim_clear(r) abort
  for [winid, ns] in items(a:r.ns)
    let buf = winbufnr(str2nr(winid))
    if buf > 0
      call nvim_buf_clear_namespace(buf, ns, 0, -1)
    endif
  endfor
endfunction

function! s:nvim_labels(r, targets) abort
  call s:nvim_clear(a:r)
  for t in a:targets
    call nvim_buf_set_extmark(winbufnr(t.winid), a:r.ns[t.winid], t.lnum - 1, t.col - 1, #{
          \ virt_text: [[s:label_text(t), 'GodaAnymotionLabel']],
          \ virt_text_pos: 'overlay',
          \ priority: 65535,
          \ })
  endfor
endfunction

function! s:vim_labels(r, targets) abort
  let i = 0
  for t in a:targets
    let opts = #{line: t.row, col: t.scol}
    let text = s:label_text(t)
    if i < len(a:r.popups)
      let id = a:r.popups[i]
      call popup_settext(id, text)
      call popup_move(id, opts)
      call popup_show(id)
    else
      call add(a:r.popups, popup_create(text, extend(opts, #{
            \ highlight: 'GodaAnymotionLabel',
            \ zindex: 250,
            \ wrap: v:false,
            \ fixed: v:true,
            \ })))
    endif
    let i += 1
  endfor
  for id in a:r.popups[i :]
    call popup_hide(id)
  endfor
endfunction
