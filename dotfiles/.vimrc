" ~/.vimrc - managed by mba12-linux-config.

set nocompatible
syntax on
filetype plugin indent on

set number relativenumber
set cursorline
set scrolloff=4

set expandtab tabstop=4 shiftwidth=4 softtabstop=4
set autoindent smartindent

set ignorecase smartcase incsearch hlsearch
set backspace=indent,eol,start
set wildmenu
set laststatus=2

set undofile
let s:undodir = expand('~/.vim/undo')
if !isdirectory(s:undodir)
  call mkdir(s:undodir, 'p')
endif
let &undodir = s:undodir
