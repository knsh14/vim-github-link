command! -range GetCommitLink <line1>,<line2>call s:get_commit_link("file")
command! -range GetCurrentBranchLink <line1>,<line2>call s:get_commit_link("branch")
command! -range GetCurrentCommitLink <line1>,<line2>call s:get_commit_link("head")

" Resolve the upstream without splitting on '/', which can occur in either name.
function! s:link_target() abort
    let l:head = get(systemlist('git symbolic-ref --quiet HEAD'), 0, '')
    if v:shell_error || empty(l:head)
        return ['origin', 'HEAD']
    endif
    let l:format = '%(upstream:remotename)%09%(upstream:remoteref)'
    let l:ref = systemlist('git for-each-ref --format=' . shellescape(l:format) . ' -- ' . shellescape(l:head))
    if !v:shell_error && !empty(l:ref)
        let l:tracking = split(l:ref[0], "\t")
        if len(l:tracking) == 2 && l:tracking[0] !=# '.' && l:tracking[1] =~# '^refs/heads/'
            return [l:tracking[0], substitute(l:tracking[1], '^refs/heads/', '', '')]
        endif
    endif
    return ['origin', substitute(l:head, '^refs/heads/', '', '')]
endfunction

function! s:get_commit_link(which_ref) range
    let s:currentdir = getcwd()
    lcd %:p:h
    let [l:remote, l:branch] = s:link_target()
    if a:which_ref == "branch"
      let s:ref = l:branch
    elseif a:which_ref == "head"
      let s:ref = system("git rev-parse HEAD")
    elseif a:which_ref == "file"
      let s:ref = system("git rev-list -1 HEAD -- " . shellescape(expand('%')))
    else
      echoerr "Unknown ref type '" . a:which_ref . "'"
      return
    endif
    call s:execute_with_ref(l:remote, s:ref, a:firstline, a:lastline)
    execute 'lcd ' . s:currentdir
endfunction

function! s:execute_with_ref(remote, ref, startline, endline)
    let s:remote = system('git remote get-url -- ' . shellescape(a:remote))
    if s:remote !~ '.*[github|gitlab].*'
        echoerr "Unknown remote host"
        return
    endif

    let s:repo = ''
    if s:remote =~ '^git'
        let s:repo = s:get_repo_url_from_git_protocol(s:remote)
    elseif s:remote =~ '^ssh'
        let s:repo = s:get_repo_url_from_ssh_protocol(s:remote)
    elseif s:remote =~ '^https'
        let s:repo = s:get_repo_url_from_https_protocol(s:remote)
    else
        echoerr "Remote doesn't match any known protocol"
        return
    endif

    let s:root = system("git rev-parse --show-toplevel")
    let s:path_from_root = strpart(expand('%:p'), strlen(s:root))

    " https://github.com/OWNER/REPO/blob/BRANCH/PATH/FROM/ROOT#LN-LM
    let s:link = s:repo . "/blob/" . a:ref . "/" . s:url_encode_path_segments(s:path_from_root)

    " Check for doc extensions and add plain query parameter, because otherwise
    " GitHub ignores the line highlight
    if s:link =~? '\v.*\.(md|rst|markdown|mdown|mkdn|md|textile|rdoc|org|creole|mediawiki|wiki|rst|asciidoc|adoc|asc|pod)$' && s:remote =~ '.*github.*'
        let s:link = s:link . "?plain=1"
    endif

    if a:startline == a:endline
        let s:link = s:link . "#L" . a:startline
    else
        if s:remote =~ '.*github.*'
            let s:link = s:link . "#L" . a:startline . "-L". a:endline
        elseif s:remote =~ '.*gitlab.*'
            let s:link = s:link . "#L" . a:startline . "-". a:endline
        endif
    endif
    let s:link = substitute(s:link, "[\n\t ]", "", "g")
    let @+ = s:link
    echo 'copied ' . s:link
endfunction

function! s:get_repo_url_from_git_protocol(uri)
    let s:matches = matchlist(a:uri, '^git@\(.*\):\(.*\)$')
    return "https://" . s:matches[1] .'/' . s:trim_git_suffix(s:matches[2])
endfunction

function! s:get_repo_url_from_ssh_protocol(uri)
    let s:matches = matchlist(a:uri, '^ssh:\/\/git@\(.\{-\}\)\/\(.*\)$')
    return "https://" . s:matches[1] .'/' . s:trim_git_suffix(s:matches[2])
endfunction

function! s:get_repo_url_from_https_protocol(uri)
    let s:matches = matchlist(a:uri, '^https:\/\/\(.*@\)\?\(.*\)$')
    return "https://" . s:trim_git_suffix(s:matches[2])
endfunction

function! s:trim_git_suffix(str)
    " strip whitespace such as trailing \r from git command output
    let s:nospace = substitute(a:str, '[[:space:]]', '', 'g')
    " strip trailing slashes so the URL doesn't end up with a double slash
    " (e.g. a remote configured as .../OWNER/REPO/ producing REPO//blob/...)
    let s:noslash = substitute(s:nospace, '\/\+$', '', '')
    return substitute(s:noslash, '\.git$', '', '')
endfunction

" copied from tpope/vim-unimpaired
function! s:url_encode(str) abort
  " iconv trick to convert utf-8 bytes to 8bits indiviual char.
  return substitute(iconv(a:str, 'latin1', 'utf-8'),'[^A-Za-z0-9_.~-]','\="%".printf("%02X",char2nr(submatch(0)))','g')
endfunction

" take a string representing a filepath and url encode the names of all of the
" files and directories
function! s:url_encode_path_segments(path) abort
    let s:segments = split(a:path, '/')
    let s:encoded_segments = map(s:segments, 's:url_encode(v:val)')
    return join(s:encoded_segments, '/')
endfunction
