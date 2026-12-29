#=
Write the packages an image holds into this repository's `image/`: `Project.toml` and `Manifest.toml`.
    julia --startup-file=no --project=TREE/scripts/sysimage plan.jl TREE
TREE is a checkout with a `warmd.toml` and `scripts/sysimage/build.jl`. The files name only public packages: a package
that TREE holds by path, and whatever depends on one, stays out.
=#
const TREE = abspath(only(ARGS))
include(joinpath(TREE, "scripts/sysimage/build.jl"))

function plan(tree::AbstractString, out::AbstractString)::Nothing
    settings = read_settings(tree)
    package_dir = joinpath(tree, settings.package)
    manifest = TOML.parsefile(joinpath(package_dir, "Manifest.toml"))
    projects = [TOML.parsefile(joinpath(package_dir, env, "Project.toml")) for env in [".", settings.project, settings.preload...]]
    packages = image_packages(settings.gpu_packages, settings.image_ignores, manifest, projects)
    kept = keys(image_sources(packages, manifest))
    entries = filter(((name, _),) -> name in kept, manifest["deps"])
    for listed in values(entries), entry in listed
        haskey(entry, "path") && error("a package by path in the image: ", entry)
        # Pkg looks up a weak dependency listed by name alone among the entries, and the image leaves some out: add the ids.
        names = get(entry, "weakdeps", nothing)
        names isa AbstractVector && (entry["weakdeps"] = Dict(name => only(manifest["deps"][name])["uuid"] for name in names))
    end
    write_toml(name, content) = open(io -> TOML.print(io, content; sorted=true), joinpath(mkpath(out), name), "w")
    write_toml("Project.toml", Dict("deps" => Dict(name => only(entries[name])["uuid"] for name in packages)))
    write_toml("Manifest.toml", merge(filter(((key, _),) -> key in ("julia_version", "manifest_format"), manifest), Dict("deps" => entries)))
    println(length(packages), " packages, ", length(entries), " with their dependencies")
    return nothing
end

plan(TREE, joinpath(@__DIR__, "image"))
