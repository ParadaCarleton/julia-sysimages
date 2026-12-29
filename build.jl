#=
Build a system image of the packages in `image/` and check it:
    julia --startup-file=no --project=compiler build.jl OUT
OUT gets `sysimage.so` and `stamp.toml`. The Julia that runs this script is the one the image fits.
=#
using PackageCompiler: PackageCompiler
using Pkg: Pkg
using TOML: TOML

"""
The CPUs the image has code for; Julia picks the best match at start.
A named Intel target omits AES-NI, which Julia's RNG emits, so the Intel targets name it.
"""
const CPU_TARGET = "haswell,-rdrnd,+aes,+pclmul;skylake,-rdrnd,+aes,+pclmul;znver3,-rdrnd;meteorlake,-rdrnd"

"""The garbage collector of this Julia build."""
collector()::String = unsafe_string(ccall(:jl_gc_active_impl, Cstring, ()))

"""Run `step` and print its wall seconds under `label`."""
function timed(step::Function, label::String)::Any
    started = time()
    result = step()
    println("STEP $label $(round(time() - started; digits=1)) s")
    return result
end

"""Load every package of `project` from `image` in a fresh process, with the packages and artifacts under another depot path."""
function check(image::AbstractString, project::AbstractString, packages::AbstractVector{<:AbstractString}, work::AbstractString)::Nothing
    depot = mkpath(joinpath(work, "other-depot"))
    foreach(folder -> symlink(joinpath(first(DEPOT_PATH), folder), joinpath(depot, folder); dir_target=true), ("packages", "artifacts"))
    code = """
    using $(join(packages, ", "))
    using Main.DepotPaths: BAKED, BUILD_DEPOT, check_relocated
    check_relocated(stdout, BAKED, BUILD_DEPOT)
    GC.gc()
    println("collector: ", unsafe_string(ccall(:jl_gc_active_impl, Cstring, ())))
    """
    julia = joinpath(Sys.BINDIR, Base.julia_exename())
    run(addenv(`$julia --sysimage=$image --startup-file=no --project=$project -e $code`, "JULIA_DEPOT_PATH" => "$depot:", "JULIA_LOAD_PATH" => "@:@stdlib"))
    return nothing
end

function main(out::AbstractString)::Nothing
    work = mktempdir(mkpath(out))
    project = cp(joinpath(@__DIR__, "image"), joinpath(work, "project"))
    image = joinpath(work, "sysimage.so")
    packages = sort!(collect(String, keys(TOML.parsefile(joinpath(project, "Project.toml"))["deps"])))
    println("Julia $VERSION, collector $(collector()), $(length(packages)) packages")
    timed("instantiate") do
        own = Base.active_project()
        Pkg.activate(project; io=devnull)
        Pkg.instantiate(; allow_autoprecomp=false)
        return Pkg.activate(own; io=devnull)
    end
    timed("create_sysimage") do
        return PackageCompiler.create_sysimage(packages; project, sysimage_path=image, cpu_target=CPU_TARGET, script=joinpath(@__DIR__, "depot_paths.jl"))
    end
    timed(() -> check(image, project, packages, work), "check")
    manifest = TOML.parsefile(joinpath(project, "Manifest.toml"))["deps"]
    stamp = Dict(
        "os" => string(Sys.KERNEL),
        "julia" => string(VERSION, "+", Base.GIT_VERSION_INFO.commit_short),
        "collector" => collector(),
        "cpu_target" => CPU_TARGET,
        "sources" => Dict(name => get(only(listed), "git-tree-sha1", "") for (name, listed) in manifest),
    )
    open(io -> TOML.print(io, stamp; sorted=true), joinpath(out, "stamp.toml"), "w")
    mv(image, joinpath(out, "sysimage.so"); force=true)
    println("DONE $(round(filesize(joinpath(out, "sysimage.so")) / 2^30; digits=2)) GiB")
    return nothing
end

main(only(ARGS))
