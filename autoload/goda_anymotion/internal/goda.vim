" Internal: the engines goda:<name>, served by the plugin "anymotion" of the
" binary built from g:goda_anymotion#config_dir. Requests:
"   unit(engine) -> 'word' | 'line'
"   begin(engine, texts, unit, opts) closes the previous session of engine;
"                                    opts: #{params: the engine's own}
"   match(engine, query) -> [indexes, positions, scores]

" Bump with anymotion.ScriptVersion (Go) when the requests change.
let s:version = 4
let s:goda = v:null
let s:units = {}

function! s:goda() abort
  if s:goda is v:null
    let s:goda = goda#configured#new('anymotion', #{
          \ version: s:version,
          \ module: 'github.com/gw31415/goda-anymotion.vim',
          \ status: v:false,
          \ })
    call s:goda.register()
  endif
  return s:goda
endfunction

function! goda_anymotion#internal#goda#build() abort
  call s:goda().build()
  call s:goda().register()
  let s:units = {}
endfunction

function! goda_anymotion#internal#goda#engine(name) abort
  call s:goda()
  return #{
        \ name: a:name,
        \ unit: function('s:unit'),
        \ begin: function('s:begin'),
        \ match: function('s:match'),
        \ }
endfunction

function! s:unit() dict abort
  if !has_key(s:units, self.name)
    let s:units[self.name] = goda#request('anymotion', 'unit', self.name)
  endif
  return s:units[self.name]
endfunction

function! s:begin(items, unit) dict abort
  call goda#request('anymotion', 'begin', self.name,
        \ map(copy(a:items), 'v:val.text'), a:unit,
        \ #{params: get(self, 'params', {})})
endfunction

function! s:match(items, query) dict abort
  let [indexes, positions, scores] =
        \ goda#request('anymotion', 'match', self.name, a:query)
  return [map(indexes, 'a:items[v:val]'), positions, scores]
endfunction
