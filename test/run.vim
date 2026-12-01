" e2e tests: run in a real Vim or Neovim with a screen (see test/run.py).
" Writes the failures to $GODA_ANYMOTION_RESULT and quits.
set nocompatible
let s:root = expand('<sfile>:p:h:h')
execute 'set runtimepath^=' . fnameescape(s:root)
set lines=30 columns=100 nowrap noswapfile hidden
let s:errors = []

function! s:reset(lines) abort
  silent! only!
  enew!
  call setline(1, a:lines)
  call cursor(1, 1)
endfunction

function! s:jump(keys, ...) abort
  call feedkeys(a:keys, 'n')
  return goda_anymotion#jump(a:0 ? a:1 : {})
endfunction

function! s:check(name, got, want) abort
  if a:got != a:want
    call add(s:errors, a:name . ': got ' . string(a:got) . ', want ' . string(a:want))
  endif
endfunction

let s:text = ['foo bar baz', 'hello world', 'foobar qux', '日本語 テスト abc']

function! s:test_enter_jumps_to_best() abort
  call s:reset(s:text)
  call s:check('moved', s:jump("qux\<CR>"), 1)
  call s:check('qux', getpos('.')[1:2], [3, 8])
endfunction

function! s:test_label() abort
  call s:reset(s:text)
  " One target: it gets the first label.
  call s:jump("hel" . 'A')
  call s:check('label', getpos('.')[1:2], [2, 1])
endfunction

function! s:test_label_not_shown_is_ignored() abort
  call s:reset(s:text)
  call s:jump("hel" . 'Z' . "\<Esc>")
  call s:check('ignored', getpos('.')[1:2], [1, 1])
endfunction

function! s:test_escape() abort
  call s:reset(s:text)
  call cursor(2, 3)
  call s:check('moved', s:jump("wor\<Esc>"), 0)
  call s:check('esc', getpos('.')[1:2], [2, 3])
endfunction

function! s:test_backspace() abort
  call s:reset(s:text)
  call s:jump("quz\<BS>x\<CR>")
  call s:check('bs', getpos('.')[1:2], [3, 8])
endfunction

function! s:test_multibyte() abort
  call s:reset(s:text)
  call s:jump("abc\<CR>")
  call s:check('multibyte', getpos('.')[1:2], [4, 21])
endfunction

function! s:test_other_window() abort
  call s:reset(s:text)
  let first = win_getid()
  vnew
  call setline(1, ['', 'zebra crossing'])
  let second = win_getid()
  call win_gotoid(first)
  call cursor(1, 1)
  call s:jump("zebr\<CR>")
  call s:check('window', win_getid(), second)
  call s:check('pos', getpos('.')[1:2], [2, 1])
  " The jump list of the window jumped to has where it was.
  execute "normal! \<C-o>"
  call s:check('jumplist', getpos('.')[1:2], [1, 1])
  call win_gotoid(first)
  call s:jump("zebr\<CR>", #{winids: [first]})
  call s:check('current only', win_getid(), first)
endfunction

function! s:test_fold() abort
  call s:reset(s:text)
  2,3fold
  call s:check('moved', s:jump("hel\<CR>"), 0)
  normal! zE
endfunction

function! s:test_funcref_engine() abort
  call s:reset(s:text)
  let s:queries = []
  function! s:prefix(items, query, opts) abort
    call add(s:queries, a:query)
    call s:check('third argument', a:opts, #{key: 'text'})
    let matched = filter(copy(a:items), 'v:val.text =~# "^" . a:query')
    return [matched, map(copy(matched), 'range(len(a:query))'),
          \ map(copy(matched), '100 - v:val.lnum')]
  endfunction
  call s:jump("ba\<CR>", #{engine: function('s:prefix')})
  call s:check('queries', s:queries, ['b', 'ba'])
  " bar (line 1) scores higher than baz (line 1)? Same line: nearer first.
  call s:check('funcref', getpos('.')[1:2], [1, 5])
endfunction

function! s:test_line_unit() abort
  call s:reset(s:text)
  call s:jump("wor\<CR>", #{unit: 'line'})
  call s:check('line unit', getpos('.')[1:2], [2, 7])
endfunction

function! s:test_labels_are_kept() abort
  let state = #{labels: {}}
  let T = {k -> #{key: k, label: ''}}
  let first = goda_anymotion#internal#target#label([T('a'), T('b'), T('c')], 'ASD', state)
  call s:check('first', map(first, 'v:val.label'), ['A', 'S', 'D'])
  let second = goda_anymotion#internal#target#label([T('c'), T('x'), T('a')], 'ASD', state)
  call s:check('kept', map(second, 'v:val.label'), ['D', 'S', 'A'])
  let third = goda_anymotion#internal#target#label([T('1'), T('2'), T('3'), T('4')], 'AS', state)
  call s:check('cut', map(third, 'v:val.key'), ['1', '2'])
endfunction

function! s:test_bad_settings() abort
  call s:reset(s:text)
  for [name, l:Do] in [
        \ ['labels', {-> goda_anymotion#jump(#{labels: 'Ab'})}],
        \ ['global labels', {-> execute('let g:goda_anymotion#labels = "AA" | call goda_anymotion#jump()')}],
        \ ['unknown key', {-> goda_anymotion#jump(#{windows: 'current'})}],
        \ ['engine', {-> goda_anymotion#jump(#{engine: 42})}],
        \ ['unit', {-> goda_anymotion#jump(#{unit: 'char'})}],
        \ ['winids', {-> goda_anymotion#jump(#{winids: [999999]})}],
        \ ]
    try
      call l:Do()
      call add(s:errors, name . ': no error')
    catch /^goda_anymotion: /
    catch
      call add(s:errors, name . ': ' . v:exception)
    endtry
    unlet! g:goda_anymotion#labels
  endfor
endfunction

function! s:test_global_variables() abort
  call s:reset(s:text)
  let g:goda_anymotion#labels = 'Z'
  call s:jump("hel" . 'Z')
  call s:check('labels', getpos('.')[1:2], [2, 1])
  unlet g:goda_anymotion#labels
  function! s:last(items, query, opts) abort
    let m = matchfuzzypos(a:items, a:query, a:opts)
    " The last match scores best.
    return [m[0], m[1], map(range(len(m[0])), 'v:val')]
  endfunction
  let g:goda_anymotion#engine = function('s:last')
  call s:jump("ba\<CR>")
  call s:check('engine', getpos('.')[1:2], [3, 1])
  unlet g:goda_anymotion#engine
endfunction

function! s:test_engine_error_is_shown() abort
  call s:reset(s:text)
  messages clear
  function! s:broken(items, query, opts) abort
    return 'nope'
  endfunction
  call s:check('moved', s:jump("f", #{engine: function('s:broken')}), 0)
  call s:check('message', execute('messages') =~# '\[goda_anymotion\] the engine must return', 1)
  call s:check('pos', getpos('.')[1:2], [1, 1])
  call s:check('matches left', filter(getmatches(), 'v:val.group =~# "^GodaAnymotion"'), [])
endfunction

function! s:test_cleanup() abort
  call s:reset(s:text)
  call s:jump("foo\<Esc>")
  call s:check('matches left', filter(getmatches(), 'v:val.group =~# "^GodaAnymotion"'), [])
  if !has('nvim')
    call s:check('popups shown', filter(popup_list(), 'popup_getpos(v:val).visible'), [])
  endif
endfunction

function! s:test_log() abort
  call s:reset(s:text)
  let g:goda_anymotion#log = tempname()
  call s:jump("qux\<CR>")
  let events = map(readfile(g:goda_anymotion#log), 'json_decode(v:val).event')
  call s:check('events', events,
        \ ['start', 'items', 'begin', 'key', 'match', 'key', 'match', 'key', 'match', 'key', 'end'])
  let last = json_decode(readfile(g:goda_anymotion#log)[-1])
  call s:check('end', [last.moved, last.query, last.cursor], [1, 'qux', [3, 8]])
  call delete(g:goda_anymotion#log)
  unlet g:goda_anymotion#log
  " A file that cannot be written does not break the jump.
  let g:goda_anymotion#log = '/nonexistent/dir/log'
  call s:reset(s:text)
  call s:check('unwritable', s:jump("qux\<CR>"), 1)
  unlet g:goda_anymotion#log
endfunction

if has('nvim')
  function! s:test_cmdheight_zero() abort
    call s:reset(s:text)
    set cmdheight=0
    let s:heights = []
    function! s:recording(items, query, opts) abort
      call add(s:heights, &cmdheight)
      return matchfuzzypos(a:items, a:query, a:opts)
    endfunction
    call s:jump("qux\<CR>", #{engine: function('s:recording')})
    call s:check('while jumping', s:heights, [1, 1, 1])
    call s:check('restored', &cmdheight, 0)
    call s:check('cmdheight 0', getpos('.')[1:2], [3, 8])
    set cmdheight=1
  endfunction
endif

" With $GODA_ANYMOTION_GODA (goda.vim) and $GODA_ANYMOTION_BIN (a binary built
" from config/), the engine goda:kasane.
if $GODA_ANYMOTION_GODA !=# '' && $GODA_ANYMOTION_BIN !=# ''
  execute 'set runtimepath+=' . fnameescape($GODA_ANYMOTION_GODA)
  let g:goda_anymotion#binary = $GODA_ANYMOTION_BIN

  function! s:test_goda_kasane() abort
    call s:reset(['foo bar', 'abc かんたんに探す', 'kantan'])
    " Romaji matches kana: the label is on the start of the match.
    call s:jump("kantan\<CR>", #{engine: 'goda:kasane'})
    call s:check('kasane', getpos('.')[1:2], [3, 1])
    call s:reset(['foo bar', 'abc かんたんに探す'])
    call s:jump("kantan\<CR>", #{engine: 'goda:kasane'})
    call s:check('kasane kana', getpos('.')[1:2], [2, 5])
    call s:check('goda running', goda#is_running('anymotion'), 1)
  endfunction

  function! s:test_goda_log() abort
    call s:reset(['foo bar', 'kantan'])
    let g:goda_anymotion#log = tempname()
    call s:jump("kantan\<CR>", #{engine: 'goda:kasane'})
    let last = json_decode(readfile(g:goda_anymotion#log)[-1])
    call s:check('stderr of goda', match(last.goda, 'kasane: loaded') >= 0, 1)
    call delete(g:goda_anymotion#log)
    unlet g:goda_anymotion#log
  endfunction

  function! s:test_goda_unknown_engine() abort
    call s:reset(['foo'])
    messages clear
    " The engine is asked its unit before any key is read.
    call s:check('moved', s:jump('', #{engine: 'goda:nope'}), 0)
    call s:check('message', execute('messages') =~# 'no engine "nope"', 1)
  endfunction
endif

let s:ran = 0
for s:name in sort(filter(map(split(execute('function /_test_'), "\n"),
      \ 'matchstr(v:val, ''<SNR>\d\+_test_\w\+'')'), 'v:val !=# ""'))
  if $GODA_ANYMOTION_TEST !=# '' && s:name !~# $GODA_ANYMOTION_TEST
    continue
  endif
  let s:ran += 1
  try
    call call(s:name, [])
  catch
    call add(s:errors, s:name . ': ' . v:exception . ' at ' . v:throwpoint)
  endtry
  " Keys a test left unread must not reach the next one.
  let s:left = ''
  while getchar(1)
    let s:left .= getcharstr()
  endwhile
  if s:left !=# ''
    call add(s:errors, s:name . ': keys left unread: ' . string(s:left))
  endif
endfor

call writefile(s:errors + ['# ' . s:ran], $GODA_ANYMOTION_RESULT)
qall!
