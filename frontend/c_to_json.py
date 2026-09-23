#!/usr/bin/env python3
"""pycparser -> curated JSON AST exporter for the lean-c-semantics surface language."""

from __future__ import annotations

import json
import os
import re
import sys
from typing import Any

from pycparser import CParser, c_ast  # type: ignore[import-untyped]

# ── comment stripper ──────────────────────────────────────────────────────────

_COMMENT_RE = re.compile(
    r'"(?:[^"\\]|\\.)*"'  # string literal – keep
    r"|'(?:[^'\\]|\\.)*'"  # char literal – keep
    r"|//[^\n]*"  # line comment – drop
    r"|/\*.*?\*/",  # block comment – drop
    re.DOTALL,
)


def _strip_comments(src: str) -> str:
    def _rep(m: re.Match[str]) -> str:
        s = m.group(0)
        if s.startswith("/*"):
            return " "
        if s.startswith("//"):
            return ""
        return s

    return _COMMENT_RE.sub(_rep, src)


# ── rejection ─────────────────────────────────────────────────────────────────


class Reject(Exception):
    pass


def _loc_str(path: str, coord: object | None) -> str:
    """GNU-format location string: file:line:col or file:line."""
    if coord is None:
        return ""
    line = getattr(coord, "line", None)
    col = getattr(coord, "column", None)
    if line is None:
        return ""
    col_part = f":{col}" if col is not None else ""
    return f"{path}:{line}{col_part}"


# ── integer constant parsing ──────────────────────────────────────────────────

_INT_SUFFIX = re.compile(r"[uUlL]+$")


def _parse_int(value: str) -> int:
    return int(_INT_SUFFIX.sub("", value), 0)


# ── exporter ──────────────────────────────────────────────────────────────────


class Exporter:
    def __init__(self) -> None:
        self._path = ""

    def _loc_dict(self, coord: object) -> dict:  # type: ignore[type-arg]
        """Return a loc dict from a pycparser Coord, or empty dict if absent."""
        if coord is None:
            return {}
        line = getattr(coord, "line", None)
        col = getattr(coord, "column", None)
        file_ = getattr(coord, "file", None)
        if line is None:
            return {}
        result: dict = {"line": line}  # type: ignore[type-arg]
        if file_:
            basename = os.path.basename(file_)
            if basename != os.path.basename(self._path):
                result["file"] = basename
        if col:
            result["col"] = col
        return result

    def _reject(self, coord: object, msg: str) -> None:
        """Raise Reject with GNU-format location prefix when coord is available."""
        loc = _loc_str(self._path, coord)
        raise Reject(f"{loc}: {msg}" if loc else msg)

    def export(self, path: str) -> dict:  # type: ignore[type-arg]
        self._path = path
        src = open(path).read()
        # reject preprocessor directives before stripping comments
        for i, line in enumerate(src.splitlines(), 1):
            if line.lstrip().startswith("#"):
                raise Reject(f"{path}:{i}: RejectPreprocessor")
        stripped = _strip_comments(src)
        parser = CParser()
        try:
            tree = parser.parse(stripped, filename=path)
        except Exception as exc:
            raise Reject("RejectUnsupported(ParseError)") from exc
        funcs = []
        for node in tree.ext:
            if isinstance(node, c_ast.FuncDef):
                funcs.append(self._func(node))
            else:
                coord = getattr(node, "coord", None)
                self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        return {"file": os.path.basename(path), "functions": funcs, "schema_version": 2}

    # ── function ──────────────────────────────────────────────────────────────

    def _func(self, node: c_ast.FuncDef) -> dict:  # type: ignore[type-arg]
        decl = node.decl
        func_decl = decl.type  # FuncDecl
        ret = self._scalar_type(func_decl.type)  # TypeDecl
        params = self._params(func_decl.args)
        body = self._block(node.body)
        result: dict = {  # type: ignore[type-arg]
            "kind": "func",
            "name": decl.name,
            "ret": ret,
            "params": params,
            "body": body,
        }
        loc = self._loc_dict(getattr(decl, "coord", None))
        if loc:
            result["loc"] = loc
        return result

    # ── types ─────────────────────────────────────────────────────────────────

    def _scalar_type(self, node: c_ast.TypeDecl) -> str:
        return self._ident_type(node.type)

    def _ident_type(self, node: object) -> str:
        coord = getattr(node, "coord", None)
        if isinstance(node, c_ast.IdentifierType):
            names = node.names
            ns = tuple(sorted(names))
            if ns == ("int",):
                return "int"
            if ns in (("long",), ("int", "long")):
                return "long"
            if ns in (("unsigned",), ("int", "unsigned")):
                return "uint"
            if ns in (("char",), ("char", "signed")):
                return "char"
            if any(x in names for x in ("float", "double")):
                self._reject(coord, "RejectFloat")
            self._reject(coord, f"RejectUnsupported(IdentifierType({names}))")
        if isinstance(node, c_ast.Struct):
            for d in node.decls or []:
                if isinstance(d, c_ast.Decl) and d.bitsize is not None:
                    self._reject(coord, "RejectBitfield")
            self._reject(coord, "RejectStruct")
        if isinstance(node, c_ast.Union):
            self._reject(coord, "RejectUnion")
        self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        raise Reject("unreachable")

    def _param_type(self, node: object) -> object:
        coord = getattr(node, "coord", None)
        if isinstance(node, c_ast.TypeDecl):
            return self._ident_type(node.type)
        if isinstance(node, c_ast.ArrayDecl):
            if node.dim is not None and not isinstance(node.dim, c_ast.Constant):
                self._reject(coord, "RejectVLA")
            inner = self._ident_type(node.type.type)
            return {"array": inner}
        if isinstance(node, c_ast.PtrDecl):
            self._reject(coord, "RejectPointer")
        self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        raise Reject("unreachable")

    def _local_type(self, node: object) -> str:
        coord = getattr(node, "coord", None)
        if isinstance(node, c_ast.TypeDecl):
            return self._ident_type(node.type)
        if isinstance(node, c_ast.ArrayDecl):
            if node.dim is not None and not isinstance(node.dim, c_ast.Constant):
                self._reject(coord, "RejectVLA")
            self._reject(coord, "RejectUnsupported(ArrayDecl)")
        if isinstance(node, c_ast.PtrDecl):
            self._reject(coord, "RejectPointer")
        self._reject(coord, f"RejectUnsupported({type(node).__name__})")
        raise Reject("unreachable")

    # ── params ────────────────────────────────────────────────────────────────

    def _params(self, param_list: Any) -> list:  # type: ignore[type-arg]
        if param_list is None:
            return []
        result = []
        for p in param_list.params:
            if isinstance(p, c_ast.EllipsisParam):
                raise Reject("RejectUnsupported(EllipsisParam)")
            ty = self._param_type(p.type)
            result.append({"name": p.name, "type": ty})
        return result

    # ── statements ────────────────────────────────────────────────────────────

    def _block(self, node: c_ast.Compound) -> list:  # type: ignore[type-arg]
        return [self._stmt(item) for item in (node.block_items or [])]

    def _block_or_single(self, node: object) -> list:  # type: ignore[type-arg]
        if isinstance(node, c_ast.Compound):
            return self._block(node)
        return [self._stmt(node)]

    def _stmt(self, node: object) -> dict:  # type: ignore[type-arg]
        coord = getattr(node, "coord", None)
        if isinstance(node, c_ast.Decl):
            result = self._decl_stmt(node)
        elif isinstance(node, c_ast.Assignment):
            result = self._assign_stmt(node)
        elif isinstance(node, c_ast.If):
            result = self._if_stmt(node)
        elif isinstance(node, c_ast.While):
            result = self._while_stmt(node)
        elif isinstance(node, c_ast.DoWhile):
            result = self._dowhile_stmt(node)
        elif isinstance(node, c_ast.For):
            result = self._for_stmt(node)
        elif isinstance(node, c_ast.Switch):
            result = self._switch_stmt(node)
        elif isinstance(node, c_ast.Break):
            result = {"kind": "break"}
        elif isinstance(node, c_ast.Return):
            result = self._return_stmt(node)
        elif isinstance(node, c_ast.Goto):
            self._reject(coord, "RejectGoto")
            raise Reject("unreachable")
        elif isinstance(node, c_ast.Continue):
            self._reject(coord, "RejectContinue")
            raise Reject("unreachable")
        elif isinstance(node, c_ast.EmptyStatement):
            self._reject(coord, "RejectUnsupported(EmptyStatement)")
            raise Reject("unreachable")
        else:
            # expression-as-statement
            result = {"kind": "exprstmt", "expr": self._expr(node)}
        loc = self._loc_dict(coord)
        if loc:
            result["loc"] = loc  # type: ignore[assignment]
        return result

    def _decl_stmt(self, node: c_ast.Decl) -> dict:  # type: ignore[type-arg]
        if node.bitsize is not None:
            raise Reject("RejectBitfield")
        ty = self._local_type(node.type)
        result: dict = {"kind": "decl", "name": node.name, "type": ty}  # type: ignore[type-arg]
        if node.init is not None:
            result["init"] = self._expr(node.init)
        return result

    def _assign_stmt(self, node: c_ast.Assignment) -> dict:  # type: ignore[type-arg]
        valid = {"=", "+=", "-=", "*=", "/=", "%="}
        if node.op not in valid:
            raise Reject(f"RejectUnsupported(Assignment.op={node.op})")
        return {
            "kind": "assign",
            "lhs": self._lv(node.lvalue),
            "op": node.op,
            "rhs": self._expr(node.rvalue),
        }

    def _if_stmt(self, node: c_ast.If) -> dict:  # type: ignore[type-arg]
        result: dict = {  # type: ignore[type-arg]
            "cond": self._expr(node.cond),
            "kind": "if",
            "then": self._block_or_single(node.iftrue),
        }
        if node.iffalse is not None:
            result["else"] = self._block_or_single(node.iffalse)
        return result

    def _while_stmt(self, node: c_ast.While) -> dict:  # type: ignore[type-arg]
        return {
            "body": self._block_or_single(node.stmt),
            "cond": self._expr(node.cond),
            "kind": "while",
        }

    def _dowhile_stmt(self, node: c_ast.DoWhile) -> dict:  # type: ignore[type-arg]
        return {
            "body": self._block_or_single(node.stmt),
            "cond": self._expr(node.cond),
            "kind": "dowhile",
        }

    def _for_stmt(self, node: c_ast.For) -> dict:  # type: ignore[type-arg]
        result: dict = {"kind": "for"}  # type: ignore[type-arg]
        if node.init is not None:
            result["init"] = self._expr_as_stmt(node.init)
        if node.cond is not None:
            result["cond"] = self._expr(node.cond)
        if node.next is not None:
            result["step"] = self._expr_as_stmt(node.next)
        result["body"] = self._block_or_single(node.stmt)
        return result

    def _expr_as_stmt(self, node: object) -> dict:  # type: ignore[type-arg]
        if isinstance(node, c_ast.Assignment):
            result = self._assign_stmt(node)
        elif isinstance(node, c_ast.Decl):
            result = self._decl_stmt(node)
        elif isinstance(node, c_ast.DeclList):
            raise Reject("RejectUnsupported(DeclList)")
        else:
            result = {"kind": "exprstmt", "expr": self._expr(node)}
        coord = getattr(node, "coord", None)
        loc = self._loc_dict(coord)
        if loc:
            result["loc"] = loc
        return result

    def _switch_stmt(self, node: c_ast.Switch) -> dict:  # type: ignore[type-arg]
        if not isinstance(node.stmt, c_ast.Compound):
            raise Reject(f"RejectUnsupported(Switch.stmt={type(node.stmt).__name__})")
        return {
            "cases": self._switch_cases(node.stmt.block_items or []),
            "kind": "switch",
            "scrut": self._expr(node.cond),
        }

    def _switch_cases(self, items: list) -> list:  # type: ignore[type-arg]
        result = []
        for item in items:
            if isinstance(item, c_ast.Case):
                vals, stmts = self._collect_case(item)
                result.append({"body": [self._stmt(s) for s in stmts], "vals": vals})
            elif isinstance(item, c_ast.Default):
                result.append(
                    {
                        "body": [self._stmt(s) for s in (item.stmts or [])],
                        "vals": "default",
                    }
                )
            else:
                raise Reject(f"RejectUnsupported({type(item).__name__})")
        return result

    def _collect_case(self, node: c_ast.Case) -> tuple:  # type: ignore[type-arg]
        vals = [self._case_val(node.expr)]
        stmts = node.stmts or []
        # flatten fallthrough: Case(expr, stmts=[Case(...)])
        while len(stmts) == 1 and isinstance(stmts[0], c_ast.Case):
            inner = stmts[0]
            vals.append(self._case_val(inner.expr))
            stmts = inner.stmts or []
        return vals, stmts

    def _case_val(self, node: object) -> int:
        if isinstance(node, c_ast.Constant):
            return _parse_int(node.value)
        if (
            isinstance(node, c_ast.UnaryOp)
            and node.op == "-"
            and isinstance(node.expr, c_ast.Constant)
        ):
            return -_parse_int(node.expr.value)
        raise Reject(f"RejectUnsupported(case_expr:{type(node).__name__})")

    def _return_stmt(self, node: c_ast.Return) -> dict:  # type: ignore[type-arg]
        result: dict = {"kind": "return"}  # type: ignore[type-arg]
        if node.expr is not None:
            result["value"] = self._expr(node.expr)
        return result

    # ── lvalues ───────────────────────────────────────────────────────────────

    def _lv(self, node: object) -> dict:  # type: ignore[type-arg]
        if isinstance(node, c_ast.ID):
            return {"kind": "var", "name": node.name}
        if isinstance(node, c_ast.ArrayRef):
            return {
                "base": self._expr(node.name),
                "idx": self._expr(node.subscript),
                "kind": "index",
            }
        raise Reject(f"RejectUnsupported(lvalue:{type(node).__name__})")

    # ── expressions ───────────────────────────────────────────────────────────

    def _expr(self, node: object) -> dict:  # type: ignore[type-arg]
        if isinstance(node, c_ast.Constant):
            if any(x in node.type for x in ("float", "double")):
                raise Reject("RejectFloat")
            try:
                val = _parse_int(node.value)
            except ValueError:
                raise Reject(f"RejectUnsupported(Constant.{node.type})")
            return {"kind": "intlit", "value": val}

        if isinstance(node, c_ast.ID):
            return {"kind": "var", "name": node.name}

        if isinstance(node, c_ast.BinaryOp):
            valid = {
                "+",
                "-",
                "*",
                "/",
                "%",
                "<",
                "<=",
                ">",
                ">=",
                "==",
                "!=",
                "&&",
                "||",
                "&",
                "|",
                "^",
                "<<",
                ">>",
            }
            if node.op not in valid:
                raise Reject(f"RejectUnsupported(BinaryOp.op={node.op})")
            return {
                "kind": "binop",
                "l": self._expr(node.left),
                "op": node.op,
                "r": self._expr(node.right),
            }

        if isinstance(node, c_ast.UnaryOp):
            return self._unary_expr(node)

        if isinstance(node, c_ast.TernaryOp):
            return {
                "cond": self._expr(node.cond),
                "f": self._expr(node.iffalse),
                "kind": "ternary",
                "t": self._expr(node.iftrue),
            }

        if isinstance(node, c_ast.ExprList):
            # comma operator: left fold
            exprs = node.exprs
            result = self._expr(exprs[0])
            for e in exprs[1:]:
                result = {"first": result, "kind": "comma", "second": self._expr(e)}
            return result

        if isinstance(node, c_ast.ArrayRef):
            return {
                "base": self._expr(node.name),
                "idx": self._expr(node.subscript),
                "kind": "index",
            }

        if isinstance(node, c_ast.FuncCall):
            if not isinstance(node.name, c_ast.ID):
                raise Reject(
                    f"RejectUnsupported(FuncCall.name={type(node.name).__name__})"
                )
            args = [self._expr(a) for a in (node.args.exprs if node.args else [])]
            return {"args": args, "kind": "call", "name": node.name.name}

        # assignment expression (e.g. inside comma in min3)
        if isinstance(node, c_ast.Assignment):
            valid = {"=", "+=", "-=", "*=", "/=", "%="}
            if node.op not in valid:
                raise Reject(f"RejectUnsupported(Assignment.op={node.op})")
            return {
                "kind": "assign",
                "lhs": self._lv(node.lvalue),
                "op": node.op,
                "rhs": self._expr(node.rvalue),
            }

        if isinstance(node, c_ast.Cast):
            self._reject(getattr(node, "coord", None), "RejectUnsupported(Cast)")

        self._reject(
            getattr(node, "coord", None), f"RejectUnsupported({type(node).__name__})"
        )
        raise Reject("unreachable")

    def _unary_expr(self, node: c_ast.UnaryOp) -> dict:  # type: ignore[type-arg]
        op = node.op
        if op == "-":
            return {"e": self._expr(node.expr), "kind": "unop", "op": "-"}
        if op == "!":
            return {"e": self._expr(node.expr), "kind": "unop", "op": "!"}
        if op == "~":
            return {"e": self._expr(node.expr), "kind": "unop", "op": "~"}
        if op == "p++":
            return {
                "kind": "incdec",
                "op": "++",
                "pos": "post",
                "target": self._lv(node.expr),
            }
        if op == "p--":
            return {
                "kind": "incdec",
                "op": "--",
                "pos": "post",
                "target": self._lv(node.expr),
            }
        if op == "++":
            return {
                "kind": "incdec",
                "op": "++",
                "pos": "pre",
                "target": self._lv(node.expr),
            }
        if op == "--":
            return {
                "kind": "incdec",
                "op": "--",
                "pos": "pre",
                "target": self._lv(node.expr),
            }
        if op in ("*", "&"):
            raise Reject("RejectPointer")
        raise Reject(f"RejectUnsupported(UnaryOp.op={op})")


# ── main ──────────────────────────────────────────────────────────────────────


def main() -> None:
    if len(sys.argv) != 2:
        print("usage: c_to_json.py <file.c>", file=sys.stderr)
        sys.exit(1)
    path = sys.argv[1]
    try:
        result = Exporter().export(path)
        print(json.dumps(result, indent=2, sort_keys=True))
    except Reject as exc:
        print(exc.args[0], file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
