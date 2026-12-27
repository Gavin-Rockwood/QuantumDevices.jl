Base.show(io::IO, ref::OperatorRef) = print(io, ref.owner, ".", ref.name)

"""
    latex(object; labels=Dict())

Return notebook mathematics without altering symbolic identities. Label keys are
Symbolics variables, OperatorRef, or bound operator identities; LaTeXString values are raw
math, while ordinary strings are escaped labels. Bound operators also accept a
physical OperatorRef fallback. Input annotations are omitted when the alias equals
the physical owner.
"""
function latex(object::MathDisplayObject; labels = Dict())
    return latex_object(object, labels)
end

function latex_object(object, labels)
    all(k -> k isa Union{Num, OperatorRef, BoundOperatorRef}, keys(labels)) ||
        throw(ArgumentError("label keys must be parameter or operator identities"))
    return latexstring(mathbody(object, labels))
end

Base.show(io::IO, ::MIME"text/latex", object::Union{OperatorRef,BoundOperatorRef}) = print(io, latex(object))

Base.show(io::IO, ref::BoundOperatorRef) = print(io, ref.input, ".operators.", ref.physical)

# A package helper only: Symbolics owns Num printing globally.
latex(object::Num; labels=Dict()) = latex_object(val(object), labels)
