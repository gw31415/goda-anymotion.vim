" goda-anymotion.vim: jump anywhere on the screen.
" The public functions are goda_anymotion#jump() and goda_anymotion#build();
" the settings are g:goda_anymotion#engine and g:goda_anymotion#labels.
" Everything under goda_anymotion#internal# is internal.

let s:default_labels = 'ASDFGHJKLQWERTYUIOPZXCVBNM'
let s:keys = ['winids', 'engine', 'labels', 'unit']

" Jump to a position chosen on the screen. Returns 1 when the cursor moved.
" Invalid {opts} or settings throw; a failure of the engine during the jump
" is shown, and 0 is returned.
function! goda_anymotion#jump(...) abort
  if a:0 > 1
    throw 'goda_anymotion: jump() takes at most one argument'
  endif
  let opts = s:opts(a:0 ? a:1 : {})
  call s:highlight()
  let L = function('goda_anymotion#internal#log#write')
  let Ms = function('goda_anymotion#internal#log#ms')
  call L('start', #{opts: opts, cmdheight: &cmdheight, mode: mode(1),
        \ winid: win_getid(), buf: bufname(), cursor: getcurpos()[1:2],
        \ version: has('nvim') ? matchstr(execute('version'), 'NVIM v\S\+') : v:version})

  let origin = #{winid: win_getid(), pos: getcurpos()}
  let state = #{query: '', targets: [], labels: {}, origin: origin}
  let render = {}
  let chosen = {}
  let error = ''
  " The prompt is echoed: with 'cmdheight' 0 (Neovim), each echo would ask
  " for hit-enter.
  let cmdheight = &cmdheight
  if cmdheight == 0
    let &cmdheight = 1
  endif
  try
    let t = reltime()
    let engine = goda_anymotion#internal#engine#new(opts.engine)
    let unit = opts.unit !=# '' ? opts.unit : engine.unit()
    let items = goda_anymotion#internal#collect#items(opts.winids, unit)
    call L('items', #{unit: unit, count: len(items), ms: Ms(t)})
    let t = reltime()
    call engine.begin(items, unit)
    let render = goda_anymotion#internal#render#open(opts.winids)
    call L('begin', #{ms: Ms(t)})
    while v:true
      call goda_anymotion#internal#render#draw(render, state.targets)
      call s:prompt(state.query)
      let c = getcharstr()
      call L('key', #{key: keytrans(c), query: state.query})
      if c ==# "\<Esc>" || c ==# "\<C-c>"
        break
      elseif c ==# "\<CR>" || c ==# "\<NL>"
        if !empty(state.targets)
          let chosen = state.targets[0]
        endif
        break
      elseif c ==# "\<BS>" || c ==# "\<C-h>"
        let state.query = strcharpart(state.query, 0, strchars(state.query) - 1)
      elseif c ==# "\<C-w>" || c ==# "\<C-u>"
        let state.query = ''
      elseif c =~# '^\u$'
        let chosen = s:by_label(state.targets, c)
        if !empty(chosen)
          break
        endif
        " Not a label shown: ignored.
        continue
      elseif s:printable(c)
        let state.query .= tolower(c)
      else
        " Other special keys and control characters: ignored.
        continue
      endif
      let t = reltime()
      let state.targets = s:update(engine, items, unit, state, opts.labels)
      call L('match', #{query: state.query, targets: len(state.targets),
            \ labelled: len(filter(copy(state.targets), 'v:val.label !=# ""')),
            \ best: map(state.targets[:4], '#{lnum: v:val.lnum, col: v:val.col,'
            \   . ' label: v:val.label, score: v:val.score}'),
            \ ms: Ms(t)})
    endwhile
  catch /^Vim:Interrupt$/
    let chosen = {}
    call L('interrupt', {})
  catch
    let chosen = {}
    let error = v:exception
    call L('error', #{exception: v:exception, throwpoint: v:throwpoint,
          \ goda: s:goda_log()})
  finally
    call s:cleanup(render)
    if &cmdheight != cmdheight
      let &cmdheight = cmdheight
    endif
  endtry

  if error !=# ''
    call s:error(error)
    return 0
  endif
  if empty(chosen)
    call L('end', #{moved: 0, query: state.query, goda: s:goda_log()})
    return 0
  endif
  let moved = s:goto(chosen)
  call L('end', #{moved: moved, query: state.query,
        \ chosen: #{winid: chosen.winid, lnum: chosen.lnum, col: chosen.col,
        \   label: chosen.label},
        \ cursor: getcurpos()[1:2], cmdheight: &cmdheight,
        \ goda: s:goda_log()})
  return moved
endfunction

" The last lines of the stderr of the goda binary, if it is used (logged
" only: not when there is no log).
function! s:goda_log() abort
  if !goda_anymotion#internal#log#enabled() || !exists('*goda#log')
    return []
  endif
  try
    let lines = goda#log('anymotion')
    " Not lines[-20:]: empty when there are fewer.
    return lines[max([0, len(lines) - 20]) :]
  catch
    return []
  endtry
endfunction

" Build the binary of the goda engines from g:goda_anymotion#config_dir.
" goda.vim builds it by itself when it is missing or outdated: this is for
" a rebuild while it runs, and what its errors say to call.
function! goda_anymotion#build() abort
  call goda_anymotion#internal#goda#build()
endfunction

" The options of a jump: {opts} of jump(), then the global variables.
function! s:opts(opts) abort
  if type(a:opts) != v:t_dict
    throw 'goda_anymotion: the argument of jump() must be a Dictionary'
  endif
  for key in keys(a:opts)
    if index(s:keys, key) < 0
      throw 'goda_anymotion: unknown key of jump(): ' . key
    endif
  endfor
  let opts = #{
        \ engine: get(a:opts, 'engine',
        \   get(g:, 'goda_anymotion#engine', function('matchfuzzypos'))),
        \ labels: get(a:opts, 'labels',
        \   get(g:, 'goda_anymotion#labels', s:default_labels)),
        \ unit: get(a:opts, 'unit', ''),
        \ }
  call s:check_labels(opts.labels)
  call goda_anymotion#internal#engine#check(opts.engine)
  if index(['', 'word', 'line'], opts.unit) < 0
    throw 'goda_anymotion: unit must be "word" or "line": ' . string(opts.unit)
  endif
  let opts.winids = has_key(a:opts, 'winids')
        \ ? s:check_winids(a:opts.winids)
        \ : goda_anymotion#internal#collect#windows()
  return opts
endfunction

function! s:check_labels(labels) abort
  if type(a:labels) != v:t_string || a:labels !~# '^\u\+$'
    throw 'goda_anymotion: labels must be upper case letters A-Z: ' . string(a:labels)
  endif
  for i in range(len(a:labels))
    if stridx(a:labels, a:labels[i]) != i
      throw 'goda_anymotion: labels has ' . a:labels[i] . ' twice'
    endif
  endfor
endfunction

function! s:check_winids(winids) abort
  if type(a:winids) != v:t_list || empty(a:winids)
    throw 'goda_anymotion: winids must be a List of window IDs'
  endif
  let tab = tabpagenr()
  for winid in a:winids
    if type(winid) != v:t_number || win_id2tabwin(winid)[0] != tab
      throw 'goda_anymotion: not a window of the current tab page: ' . string(winid)
    endif
  endfor
  return copy(a:winids)
endfunction

function! s:highlight() abort
  highlight default link GodaAnymotionBackdrop Comment
  highlight default link GodaAnymotionMatch Search
  highlight default link GodaAnymotionLabel IncSearch
endfunction

function! s:prompt(query) abort
  redraw
  echohl Question
  echon 'anymotion> '
  echohl None
  echon a:query
endfunction

function! s:printable(c) abort
  return strchars(a:c) == 1 && a:c !~# '^[\x00-\x1f\x7f]' && a:c[0] !=# "\x80"
endfunction

" Match the query and label the targets.
function! s:update(engine, items, unit, state, labels) abort
  if a:state.query ==# ''
    let a:state.labels = {}
    return []
  endif
  let result = a:engine.match(a:items, a:state.query)
  let targets = goda_anymotion#internal#target#from_matches(result, a:unit)
  call goda_anymotion#internal#target#sort(targets, a:state.origin)
  return goda_anymotion#internal#target#label(targets, a:labels, a:state)
endfunction

function! s:by_label(targets, label) abort
  for t in a:targets
    if t.label ==# a:label
      return t
    endif
  endfor
  return {}
endfunction

" Each step on its own: one that fails does not skip the others.
function! s:cleanup(render) abort
  if !empty(a:render)
    try
      call goda_anymotion#internal#render#close(a:render)
    catch
    endtry
  endif
  redraw
  echo ''
endfunction

function! s:error(msg) abort
  echohl ErrorMsg
  echomsg '[goda_anymotion] ' . substitute(a:msg, '^goda_anymotion: ', '', '')
  echohl None
endfunction

" Move to {target}, as a jump (in the jumplist of the window moved to).
function! s:goto(target) abort
  if !win_gotoid(a:target.winid)
    call s:error('the window to jump to was closed')
    return 0
  endif
  if line('.') != a:target.lnum || col('.') != a:target.col
    normal! m'
  endif
  call cursor(a:target.lnum, a:target.col)
  return 1
endfunction
