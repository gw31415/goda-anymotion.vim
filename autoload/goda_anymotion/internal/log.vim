" Internal: the debug log, one JSON object per line appended to the file
" g:goda_anymotion#log (none when it is not set or empty).

function! goda_anymotion#internal#log#enabled() abort
  return type(get(g:, 'goda_anymotion#log', '')) == v:t_string
        \ && get(g:, 'goda_anymotion#log', '') !=# ''
endfunction

" Append {data} (a Dictionary) as the event {event}. Never throws: a log that
" cannot be written must not break a jump.
function! goda_anymotion#internal#log#write(event, data) abort
  if !goda_anymotion#internal#log#enabled()
    return
  endif
  try
    let rec = extend(#{time: strftime('%Y-%m-%d %H:%M:%S'), event: a:event},
          \ s:plain(a:data))
    call writefile([json_encode(rec)], expand(g:goda_anymotion#log), 'a')
  catch
  endtry
endfunction

" Milliseconds since {start} (a reltime()).
function! goda_anymotion#internal#log#ms(start) abort
  return float2nr(reltimefloat(reltime(a:start)) * 1000)
endfunction

" A value json_encode() takes: Funcrefs and the like as strings.
function! s:plain(v) abort
  let t = type(a:v)
  if t == v:t_dict
    let d = {}
    for k in keys(a:v)
      let d[k] = s:plain(a:v[k])
    endfor
    return d
  elseif t == v:t_list
    return map(copy(a:v), {_, v -> s:plain(v)})
  " 7: v:null (v:t_none of Vim, not in Neovim)
  " 7: v:null (v:t_none, which Neovim does not have)
  elseif index([v:t_number, v:t_string, v:t_float, v:t_bool, 7], t) >= 0
    return a:v
  endif
  return string(a:v)
endfunction
