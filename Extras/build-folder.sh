# Sourced by build.sh and release.sh, not run on its own: keeps build.noindex
# from growing build after build.
#
# Xcode's compilation cache grows with every build and is never pruned. Past
# this size it's cleared, and the next build starts it afresh (a few minutes
# longer than usual).
CACHE_LIMIT_GB=4

# trim_compilation_cache <derived data folder>
trim_compilation_cache() {
    local cache="$1/CompilationCache.noindex" kb
    [[ -d "$cache" ]] || return 0
    kb=$(du -sk "$cache" | cut -f1)
    if (( kb > CACHE_LIMIT_GB * 1024 * 1024 )); then
        rm -rf "$cache"
        echo "Cleared Xcode's compilation cache ($(( kb / 1024 / 1024 )) GB); the next build makes it again"
    fi
}
