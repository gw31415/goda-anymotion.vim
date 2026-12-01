" Internal: engines. An engine is a Funcref (or the name of a function)
" called as matchfuzzypos() is: Engine(items, query, #{key: 'text'}) ->
" [matched, positions, scores]; or 'goda:<name>', an engine of the binary
" built from the configuration module of the user.

" Throw when {spec} cannot be an engine.
function! goda_anymotion#internal#engine#check(spec) abort
  if type(a:spec) == v:t_func
    return
  elseif type(a:spec) == v:t_string && a:spec =~# '^goda:.'
    return
  elseif type(a:spec) == v:t_string && (exists('*' . a:spec) || a:spec =~# '^\h[[:alnum:]_#]*#\h\w*$')
    return
  endif
  throw 'goda_anymotion: engine must be a Funcref, a function name or "goda:<name>": '
        \ . string(a:spec)
endfunction

" The engine {spec} for one jump: #{unit(), begin(items, unit),
" match(items, query) -> [matched, positions, scores]}.
function! goda_anymotion#internal#engine#new(spec) abort
  if type(a:spec) == v:t_string && a:spec =~# '^goda:'
    return goda_anymotion#internal#goda#engine(a:spec[5:])
  endif
  return #{
        \ fn: type(a:spec) == v:t_func ? a:spec : function(a:spec),
        \ unit: {-> 'word'},
        \ begin: {items, unit -> 0},
        \ match: function('s:match'),
        \ }
endfunction

function! s:match(items, query) dict abort
  return s:checked(call(self.fn, [a:items, a:query, #{key: 'text'}]))
endfunction

" {result} of an engine, or throw why it is not one.
function! s:checked(result) abort
  if type(a:result) != v:t_list || len(a:result) != 3
        \ || type(a:result[0]) != v:t_list
        \ || len(a:result[0]) != len(a:result[1])
        \ || len(a:result[0]) != len(a:result[2])
    throw 'goda_anymotion: the engine must return [matched, positions, scores] of the same length'
  endif
  return a:result
endfunction
