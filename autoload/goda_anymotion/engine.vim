" Engines: what matches the query against the items.
"
" An engine is a Dictionary:
"   match(items, query, ctx) -> [matched, positions, scores]
"       the arguments and the result of matchfuzzypos(): {items} is a List
"       of Dictionaries with "text", {ctx} has key: 'text' (and unit, session,
"       opts), so that function('matchfuzzypos') is an engine (the default);
"       {matched} the items that match (the same Dictionaries), {positions}
"       the 0-based character indexes matched in their text, {scores} higher
"       is better.
"   begin(items, ctx) -> session   (optional) once, before the first match;
"                                  the result is ctx.session
"   end(ctx)                       (optional) once, after the last match
"   unit                           (optional) 'word' (default) or 'line'

let s:engines = {}

" Register {engine} (a Dictionary as above, or a Funcref as its match) as
" {name}.
function! goda_anymotion#engine#register(name, engine) abort
  if a:name =~# '^goda:'
    throw 'goda-anymotion: the engine names goda:* are reserved: ' . a:name
  endif
  let s:engines[a:name] = s:normalize(a:engine, a:name)
endfunction

" The engine {spec}: a name, a Funcref or a Dictionary.
function! goda_anymotion#engine#resolve(spec) abort
  if type(a:spec) == v:t_func
    return s:normalize(a:spec, string(a:spec))
  elseif type(a:spec) == v:t_dict
    return s:normalize(a:spec, get(a:spec, 'name', 'anonymous'))
  elseif type(a:spec) != v:t_string
    throw 'goda-anymotion: engine must be a name, a Funcref or a Dictionary: ' . string(a:spec)
  elseif a:spec =~# '^goda:.'
    return goda_anymotion#engine#goda#new(a:spec[5:])
  elseif has_key(s:engines, a:spec)
    return s:engines[a:spec]
  endif
  throw 'goda-anymotion: unknown engine: ' . a:spec
endfunction

function! goda_anymotion#engine#begin(engine, items, ctx) abort
  if has_key(a:engine, 'begin')
    return a:engine.begin(a:items, a:ctx)
  endif
  return v:null
endfunction

function! goda_anymotion#engine#match(engine, items, query, ctx) abort
  let result = a:engine.match(a:items, a:query, a:ctx)
  if type(result) != v:t_list || len(result) != 3
        \ || len(result[0]) != len(result[1]) || len(result[0]) != len(result[2])
    throw 'goda-anymotion: engine ' . a:engine.name
          \ . ' must return [matched, positions, scores] of the same length'
  endif
  return result
endfunction

function! goda_anymotion#engine#end(engine, ctx) abort
  if has_key(a:engine, 'end')
    call a:engine.end(a:ctx)
  endif
endfunction

function! s:normalize(engine, name) abort
  if type(a:engine) == v:t_func
    return #{name: a:name, match: a:engine, unit: 'word'}
  endif
  if type(a:engine) != v:t_dict || !has_key(a:engine, 'match')
    throw 'goda-anymotion: an engine is a Funcref or a Dictionary with "match": ' . a:name
  endif
  return extend(#{name: a:name, unit: 'word'}, a:engine)
endfunction
