" Highlight groups, defined by the first jump and again after :colorscheme.

function! goda_anymotion#highlight#define() abort
  highlight default link GodaAnymotionBackdrop Comment
  highlight default link GodaAnymotionMatch Search
  highlight default link GodaAnymotionLabel IncSearch
  highlight default link GodaAnymotionPrompt Question
  if !exists('#goda_anymotion_highlight')
    augroup goda_anymotion_highlight
      autocmd!
      autocmd ColorScheme * call goda_anymotion#highlight#define()
    augroup END
  endif
endfunction
