" Engines served by the goda.vim binary of the user: goda:<name>.
"
" The binary is built from the configuration module of the user
" (g:goda_anymotion#config_dir), which gives the engines to
" anymotion.Plugin() (Go). Requests of the plugin "anymotion":
"   begin(engine, texts, opts) -> session   the texts of the items, once
"   match(session, query) -> [indexes, positions, scores]
"   end(session)                            (notification)

" Bump with ScriptVersion of the Go plugin when the requests change.
let s:version = 1
let s:goda = v:null

function! s:goda() abort
  if s:goda is v:null
    let s:goda = goda#configured#new('anymotion', #{
          \ version: s:version,
          \ module: 'github.com/gw31415/goda-anymotion.vim',
          \ })
    call s:goda.register()
  endif
  return s:goda
endfunction

function! goda_anymotion#engine#goda#build() abort
  call s:goda().build()
  call s:goda().register()
endfunction

function! goda_anymotion#engine#goda#new(name) abort
  call s:goda()
  return #{
        \ name: 'goda:' . a:name,
        \ engine: a:name,
        \ begin: function('s:begin'),
        \ match: function('s:match'),
        \ end: function('s:end'),
        \ unit: 'line',
        \ }
endfunction

function! s:begin(items, ctx) dict abort
  let texts = map(copy(a:items), 'v:val.text')
  return goda#request('anymotion', 'begin', self.engine, texts,
        \ #{unit: a:ctx.unit, opts: a:ctx.opts.engine_opts})
endfunction

function! s:match(items, query, ctx) dict abort
  let [indexes, positions, scores] =
        \ goda#request('anymotion', 'match', a:ctx.session, a:query)
  return [map(indexes, 'a:items[v:val]'), positions, scores]
endfunction

function! s:end(ctx) dict abort
  if a:ctx.session isnot v:null
    call goda#notify('anymotion', 'end', a:ctx.session)
  endif
endfunction
