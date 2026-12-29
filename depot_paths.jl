"""
Point the image's packages at the depot of the machine that runs the image.

A package can keep a path into its depot in a constant, as KernelAbstractions does with its OpenCL library. The image
stores that constant with the depot of the build machine. `build.jl` runs this file as the image's last code: `BAKED` then
lists those constants, and `__init__` corrects them at each start.
"""
module DepotPaths

"""A constant of a package, by its module and name."""
const Binding = @NamedTuple{home::Module, name::Symbol}

"""Identify LLVM.jl by its package UUID."""
const LLVM_PACKAGE = Base.PkgId(Base.UUID("929cbde3-209d-540e-8aea-75f648917ca0"), "LLVM")

"""
Preserve LLVM's fallback path to keep its compiled methods valid.
LLVM uses the fallback before LLVMExtra_jll supplies the local library path.

```julia
keeps_build_path(Main, :precompiled_extra_path) # false
```
"""
keeps_build_path(home::Module, name::Symbol)::Bool =
    name === :precompiled_extra_path && home === Base.maybe_root_module(LLVM_PACKAGE)

"""Whether the absolute `path` names `depot` or one of its descendants."""
function inside(path::AbstractString, depot::AbstractString)::Bool
    isabspath(path) || return false
    root = joinpath(normpath(depot), "")
    normalized = normpath(path)
    return startswith(normalized, root) || joinpath(normalized, "") == root
end

"""
The constants of `modules` and their inner modules that hold a path inside `depot`.
Skip this module and LLVM.jl's fallback path.
"""
function baked_paths(modules::AbstractVector{Module}, depot::AbstractString)::Vector{Binding}
    homes = filter!(!=(@__MODULE__), unique(modules))
    seen = Base.IdSet{Module}(homes)
    push!(seen, @__MODULE__)
    found = Binding[]
    for home in homes, name in names(home; all=true)
        isdefined(home, name) && isconst(home, name) || continue
        keeps_build_path(home, name) && continue
        held = getglobal(home, name)
        if held isa Module && parentmodule(held) === home && held ∉ seen
            push!(seen, held)
            push!(homes, held)
        elseif held isa String && Base.binding_module(home, name) === home && inside(held, depot)
            push!(found, (; home, name))
        end
    end
    return found
end

"""`path` of the depot `from` in the first of `depots` that holds it, or in the first depot when none does."""
function rerooted(path::AbstractString, from::AbstractString, depots::AbstractVector{<:AbstractString})::String
    relative = relpath(path, from)
    for depot in depots
        candidate = relative == "." ? String(depot) : joinpath(depot, relative)
        ispath(candidate) && return candidate
    end
    return relative == "." ? String(first(depots)) : joinpath(first(depots), relative)
end

"""Move each of `bindings` from the depot `from` to `depots`."""
function reroot!(bindings::AbstractVector{Binding}, from::AbstractString, depots::AbstractVector{<:AbstractString})::Nothing
    for (; home, name) in bindings
        original = getglobal(home, name)
        original isa AbstractString && inside(original, from) || continue
        path = rerooted(original, from, depots)
        normpath(original) == normpath(path) || Core.eval(home, :(const $name = $path))
    end
    return nothing
end

"""Report relocated bindings. Raise an error with the names of bindings that still point into the build depot."""
function check_relocated(output::IO, bindings::AbstractVector{Binding}, build_depot::AbstractString)::Nothing
    kept = join((string(home, ".", name) for (; home, name) in bindings if inside(getglobal(home, name), build_depot)), ", ")
    isempty(kept) || error("the image keeps paths into the depot of its build: ", kept)
    println(output, "SYSIMAGE-PATHS ", length(bindings), " constants follow the depot")
    return nothing
end

const BUILD_DEPOT = first(DEPOT_PATH)
const BAKED = baked_paths(collect(Module, values(Base.loaded_modules)), BUILD_DEPOT)

"""Julia forbids changes to a baked module while it writes a package's cache file, so such a process keeps the paths."""
function __init__()::Nothing
    writes_cache = ccall(:jl_generating_output, Cint, ()) != 0
    writes_cache || reroot!(BAKED, BUILD_DEPOT, DEPOT_PATH)
    return nothing
end

end
