" goda-anymotion.vim: jump anywhere on screen.
" The entry points are goda_anymotion#setup() and goda_anymotion#jump().

let s:default = #{
      \ engine: function('matchfuzzypos'),
      \ windows: 'visible',
      \ labels: 'ASDFGHJKLQWERTYUIOPZXCVBNM',
      \ unit: '',
      \ word_patterns: [
      \   '[0-9a-zA-Z_-]\+',
      \   '\%([0-9a-zA-Z_-]\|[.]\)\+',
      \   '\%([0-9a-zA-Z_-]\|[().#]\)\+',
      \   '[^\x00-\x7f]\+',
      \ ],
      \ min_query: 1,
      \ sort: 'score',
      \ jumplist: v:true,
      \ prompt: 'anymotion> ',
      \ engine_opts: {},
      \ }

let s:config = deepcopy(s:default)

" Set the defaults of goda_anymotion#jump(). Keys not given keep their value.
function! goda_anymotion#setup(opts) abort
  let config = extend(deepcopy(s:config), a:opts)
  call s:validate(config)
  let s:config = config
endfunction

" The current configuration (a copy).
function! goda_anymotion#config() abort
  return deepcopy(s:config)
endfunction

function! s:validate(config) abort
  let labels = a:config.labels
  if type(labels) != v:t_string || labels !~# '^\u\+$'
    throw 'goda-anymotion: labels must be upper case letters A-Z: ' . string(labels)
  endif
  for i in range(len(labels))
    if stridx(labels, labels[i]) != i
      throw 'goda-anymotion: labels has ' . labels[i] . ' twice'
    endif
  endfor
  if index(['visible', 'current'], a:config.windows) < 0
    throw 'goda-anymotion: windows must be "visible" or "current": ' . string(a:config.windows)
  endif
  if index(['score', 'distance'], a:config.sort) < 0
    throw 'goda-anymotion: sort must be "score" or "distance": ' . string(a:config.sort)
  endif
  if index(['', 'word', 'line'], a:config.unit) < 0
    throw 'goda-anymotion: unit must be "word" or "line": ' . string(a:config.unit)
  endif
endfunction

" Build the binary of the goda engines (see :help goda_anymotion-goda).
function! goda_anymotion#build() abort
  call goda_anymotion#engine#goda#build()
endfunction

" Jump to a position chosen on the screen. {opts} overrides the defaults of
" goda_anymotion#setup() for this call only. Returns 1 when the cursor moved.
function! goda_anymotion#jump(...) abort
  let opts = extend(deepcopy(s:config), a:0 ? a:1 : {})
  call s:validate(opts)
  call goda_anymotion#highlight#define()

  let engine = goda_anymotion#engine#resolve(opts.engine)
  let unit = opts.unit !=# '' ? opts.unit : get(engine, 'unit', 'word')
  let origin = #{winid: win_getid(), pos: getcurpos()}
  let items = goda_anymotion#collect#items(opts, unit)
  " key: matchfuzzypos() reads it, so that it is an engine as it is.
  let ctx = #{key: 'text', unit: unit, opts: opts, session: v:null}

  let state = #{
        \ query: '',
        \ targets: [],
        \ labels: {},
        \ origin: origin,
        \ }
  let render = goda_anymotion#render#open(goda_anymotion#collect#windows(opts))
  let chosen = {}
  let began = v:false
  try
    let ctx.session = goda_anymotion#engine#begin(engine, items, ctx)
    let began = v:true
    while v:true
      call goda_anymotion#render#draw(render, state.targets)
      call s:prompt(opts, state.query)
      let c = s:getchar()
      if c ==# "\<Esc>" || c ==# "\<C-c>" || c ==# "\<C-[>" || c ==# ''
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
        " Not a label shown: ignore it.
        continue
      elseif s:printable(c)
        let state.query .= tolower(c)
      else
        continue
      endif
      let state.targets = s:update(engine, items, ctx, state, opts)
    endwhile
  catch /^Vim:Interrupt$/
    let chosen = {}
  finally
    call goda_anymotion#render#close(render)
    if began
      call goda_anymotion#engine#end(engine, ctx)
    endif
    redraw
    echo ''
  endtry

  if empty(chosen)
    return 0
  endif
  call s:goto(chosen, opts)
  return 1
endfunction

function! s:getchar() abort
  let c = getcharstr()
  return c
endfunction

function! s:printable(c) abort
  return strchars(a:c) == 1 && a:c !~# '^[\x00-\x1f\x7f]' && a:c[0] !=# "\x80"
endfunction

function! s:prompt(opts, query) abort
  redraw
  echohl GodaAnymotionPrompt
  echon a:opts.prompt
  echohl None
  echon a:query
endfunction

" Match the query and label the targets.
function! s:update(engine, items, ctx, state, opts) abort
  if strchars(a:state.query) < a:opts.min_query
    let a:state.labels = {}
    return []
  endif
  let result = goda_anymotion#engine#match(a:engine, a:items, a:state.query, a:ctx)
  let targets = goda_anymotion#target#from_matches(a:items, result, a:ctx.unit)
  call goda_anymotion#target#sort(targets, a:opts.sort, a:state.origin)
  let targets = goda_anymotion#target#label(targets, a:opts.labels, a:state)
  return targets
endfunction

function! s:by_label(targets, label) abort
  for t in a:targets
    if t.label ==# a:label
      return t
    endif
  endfor
  return {}
endfunction

function! s:goto(target, opts) abort
  if a:opts.jumplist
    call win_execute(a:target.winid, "normal! m'")
  endif
  call win_gotoid(a:target.winid)
  call cursor(a:target.lnum, a:target.col)
  if exists('#User#GodaAnymotionJumpPost')
    doautocmd <nomodeline> User GodaAnymotionJumpPost
  endif
endfunction
