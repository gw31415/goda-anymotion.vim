" goda-anymotion.vim: jump anywhere on the screen.
" The public functions are goda_anymotion#jump() and goda_anymotion#build();
" the settings are g:goda_anymotion#engine and g:goda_anymotion#labels.
" Everything under goda_anymotion#internal# is internal.

let s:default_labels = 'ASDFGHJKLQWERTYUIOPZXCVBNM'
let s:keys = ['winids', 'engine', 'labels', 'unit', 'params']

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
  call L('start', #{opts: opts, mode: mode(1),
        \ winid: win_getid(), buf: bufname(), cursor: getcurpos()[1:2],
        \ version: has('nvim') ? matchstr(execute('version'), 'NVIM v\S\+') : v:version})

  let origin = #{winid: win_getid(), pos: getcurpos()}
  let state = #{query: '', targets: [], labels: {}, origin: origin}
  let render = {}
  let chosen = {}
  let error = ''
  try
    let t = reltime()
    let engine = goda_anymotion#internal#engine#new(opts.engine)
    let engine.params = opts.params
    let unit = opts.unit !=# '' ? opts.unit : engine.unit()
    let items = goda_anymotion#internal#collect#items(opts.winids, unit)
    call L('items', #{unit: unit, count: len(items), ms: Ms(t)})
    let t = reltime()
    call engine.begin(items, unit)
    let render = goda_anymotion#internal#render#open(opts.winids)
    call L('begin', #{ms: Ms(t)})
    call goda_anymotion#internal#render#draw(render, state.targets)
    redraw
    " The query is read with input() on the command line, as fzyselect.vim
    " does: the command-line keys and mappings (and an input method on it)
    " work, and nothing is echoed. Each change matches again (s:changed()).
    let s:jump = #{engine: engine, items: items, unit: unit, state: state,
          \ labels: opts.labels, render: render, line: '', chosen: {},
          \ error: '', log: L, ms: Ms}
    augroup goda_anymotion_input
      autocmd!
      autocmd CmdlineChanged @ call s:changed()
      if has('nvim')
        " With 'cmdheight' 0, input() run by a command (this <Cmd> mapping)
        " starts the message area on a new line: it shows blank lines above
        " the prompt until the line changes. Redraw them away, and draw the
        " prompt again.
        autocmd CmdlineEnter @ ++once call s:redraw_cmdline()
      endif
    augroup END
    try
      let line = input('anymotion> ')
    finally
      autocmd! goda_anymotion_input
    endtry
    call L('input', #{line: line, query: state.query})
    if s:jump.error !=# ''
      let error = s:jump.error
    elseif !empty(s:jump.chosen)
      let chosen = s:jump.chosen
    elseif line !=# '' && !empty(state.targets)
      " <CR>: the best match.
      let chosen = state.targets[0]
    endif
  catch /^Vim:Interrupt$/
    let chosen = {}
    call L('interrupt', {})
  catch
    let chosen = {}
    let error = v:exception
    call L('error', #{exception: v:exception, throwpoint: v:throwpoint,
          \ goda: s:goda_log()})
  finally
    let s:jump = {}
    call s:cleanup(render)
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
        \ cursor: getcurpos()[1:2], goda: s:goda_log()})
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
        \ params: get(a:opts, 'params',
        \   get(g:, 'goda_anymotion#engine_params', {})),
        \ }
  call s:check_labels(opts.labels)
  call goda_anymotion#internal#engine#check(opts.engine)
  if opts.params is# [] || (type(opts.params) == v:t_list && empty(opts.params))
    " {} of Lua (vim.g) is an empty List.
    let opts.params = {}
  endif
  if type(opts.params) != v:t_dict
    throw 'goda_anymotion: params must be a Dictionary: ' . string(opts.params)
  endif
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

" The default highlights, from the color scheme (defined at each jump, as a
" color scheme clears them):
" - GodaAnymotionBackdrop: the text made faint, keeping its colors (the
"   "dim" attribute of Neovim; NonText in Vim, which has none).
" - GodaAnymotionMatch: a background that stands out a little, Visual (not
"   CursorLine: the line of the cursor has it already).
" - GodaAnymotionLabel: the primary color of the scheme (Function) in bold.
function! s:highlight() abort
  if has('nvim')
    highlight default GodaAnymotionBackdrop cterm=dim gui=dim
  else
    highlight default link GodaAnymotionBackdrop NonText
  endif
  highlight default link GodaAnymotionMatch Visual
  " Kept when it has settings (of the user): :highlight default.
  let id = synIDtrans(hlID('Function'))
  let attrs = ['cterm=bold', 'gui=bold']
  for [mode, key] in [['gui', 'guifg'], ['cterm', 'ctermfg']]
    let fg = synIDattr(id, 'fg#', mode)
    if fg !=# '' && fg !=# '-1'
      call add(attrs, key . '=' . fg)
    endif
  endfor
  execute 'highlight default GodaAnymotionLabel' join(attrs)
endfunction

" CmdlineChanged of the input() of a jump: the line is the query, but for an
" upper case letter typed last, which chooses the target of that label (and
" ends the input) or, not a label shown, is taken back.
function! s:changed() abort
  let j = s:jump
  if empty(j) || j.error !=# '' || !empty(j.chosen)
    return
  endif
  let line = getcmdline()
  if line ==# j.line
    return
  endif
  call j.log('key', #{line: line, before: j.line})
  try
    let last = strcharpart(line, strchars(line) - 1)
    if strcharpart(line, 0, strchars(line) - 1) ==# j.line && last =~# '^\u$'
      let target = s:by_label(j.state.targets, last)
      if !empty(target)
        let j.chosen = target
        call feedkeys("\<CR>", 'n')
      else
        call setcmdline(j.line)
      endif
      return
    endif
    let j.line = line
    let j.state.query = tolower(line)
    let t = reltime()
    let j.state.targets = s:update(j.engine, j.items, j.unit, j.state, j.labels)
    call j.log('match', #{query: j.state.query, targets: len(j.state.targets),
          \ labelled: len(filter(copy(j.state.targets), 'v:val.label !=# ""')),
          \ best: map(j.state.targets[:4], '#{lnum: v:val.lnum, col: v:val.col,'
          \   . ' label: v:val.label, score: v:val.score}'),
          \ ms: j.ms(t)})
    call goda_anymotion#internal#render#draw(j.render, j.state.targets)
    call s:redraw_cmdline()
  catch
    let j.error = v:exception
    call j.log('error', #{exception: v:exception, throwpoint: v:throwpoint,
          \ goda: s:goda_log()})
    " Not <Esc>: from feedkeys() it would enter the line, as 'cpoptions' x.
    call feedkeys("\<C-c>", 'n')
  endtry
endfunction

let s:jump = {}

" Redraw the screen while on the command line. In Neovim with 'cmdheight' 0
" a :redraw there leaves the cursor of the command line where it was (one
" cell to the right of an empty line after <BS>), and the blank lines that
" input() run by a command shows above the prompt: draw the line and the
" cursor again.
function! s:redraw_cmdline() abort
  redraw
  if has('nvim')
    call setcmdline(getcmdline(), getcmdpos())
    call nvim__redraw(#{cursor: v:true, flush: v:true})
  endif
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
  " Clear the prompt left on the command line; not with 'cmdheight' 0,
  " where an echo would ask for hit-enter.
  if &cmdheight > 0
    echo ''
  endif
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
