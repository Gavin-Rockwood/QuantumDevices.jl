"""
    Control(name, target, pulse; relative=true)

Bind a numerical pulse to a Hamiltonian parameter. `relative=true` adds the
captured idle value of `target` once, including outside the pulse window and in
sequence gaps. `relative=false` uses the full pulse value. A finite number adds
that baseline; a parameter identity or exact full String/Symbol name adds that
parameter's captured value. Pulse offsets stay numerical.
Mapped `ControlInput` channels require `relative=false` or a finite real voltage
baseline; they have no captured voltage parameter for `relative=true` or names.
"""
struct Control{P <: AbstractPulse}
    name::Symbol
    target::Union{Num,ControlInput}
    pulse::P
    relative::Union{Bool,Number,String,Symbol}
    function Control(name::Symbol, target, pulse::P; relative=true) where {P <: AbstractPulse}
        (target isa ControlInput || is_parameter(target)) || throw(ArgumentError("control target must be an atomic Symbolics variable"))
        relative isa AbstractString && (relative=String(relative))
        relative isa Symbol && (relative=string(relative))
        if relative isa Bool
            target isa ControlInput && relative && throw(ArgumentError("mapped controls have no captured voltage baseline; use relative=false or a finite real voltage baseline"))
        elseif relative isa Num
            is_parameter(relative) || throw(ArgumentError("relative parameter must be an atomic Symbolics variable"))
            target isa ControlInput && throw(ArgumentError("mapped controls require a numerical voltage baseline"))
        elseif relative isa String
            target isa ControlInput && throw(ArgumentError("mapped controls require a numerical voltage baseline"))
        elseif relative isa Number
            concrete_parameter_value(relative) || throw(ArgumentError("relative baseline must be a finite concrete number"))
            target isa ControlInput && !(relative isa Real) && throw(ArgumentError("mapped control voltage baseline must be real"))
        else
            throw(ArgumentError("relative must be a Boolean, finite number, or parameter identity or full name"))
        end
        return new{P}(name, target, pulse, relative)
    end
end

Control(name::Symbol,target,recipe::AbstractPulseRecipe;kwargs...) = Control(name,target,Pulse(recipe);kwargs...)

# Boolean policy and numerical baselines differ even when Julia equates true and 1.
_control_relative_key(value::Bool) = (:policy,value)
_control_relative_key(value::Num) = (:parameter,value)
_control_relative_key(value::Union{String,Symbol}) = (:parameter_name,string(value))
_control_relative_key(value::Number) = (:baseline,value)
