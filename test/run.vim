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
  call s:jump("zebr\<CR>", #{windows: 'current'})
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
  function! s:prefix(items, query, ctx) abort
    call add(s:queries, a:query)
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
  let t = {k -> #{key: k, label: ''}}
  let first = goda_anymotion#target#label([t('a'), t('b'), t('c')], 'ASD', state)
  call s:check('first', map(first, 'v:val.label'), ['A', 'S', 'D'])
  let second = goda_anymotion#target#label([t('c'), t('x'), t('a')], 'ASD', state)
  call s:check('kept', map(second, 'v:val.label'), ['D', 'S', 'A'])
  let third = goda_anymotion#target#label([t('1'), t('2'), t('3'), t('4')], 'AS', state)
  call s:check('cut', map(third, 'v:val.key'), ['1', '2'])
endfunction

function! s:test_bad_labels() abort
  try
    call goda_anymotion#setup(#{labels: 'Ab'})
    call add(s:errors, 'labels: no error')
  catch /^goda-anymotion: labels/
  endtry
endfunction

function! s:test_cleanup() abort
  call s:reset(s:text)
  call s:jump("foo\<Esc>")
  call s:check('matches left', filter(getmatches(), 'v:val.group =~# "^GodaAnymotion"'), [])
  if !has('nvim')
    call s:check('popups shown', filter(popup_list(), 'popup_getpos(v:val).visible'), [])
  endif
endfunction

for s:name in sort(filter(map(split(execute('function /^<SNR>\d\+_test_'), "\n"),
      \ 'matchstr(v:val, ''<SNR>\d\+_test_\w\+'')'), 'v:val !=# ""'))
  try
    call call(s:name, [])
  catch
    call add(s:errors, s:name . ': ' . v:exception . ' at ' . v:throwpoint)
  endtry
endfor

call writefile(s:errors, $GODA_ANYMOTION_RESULT)
qall!
