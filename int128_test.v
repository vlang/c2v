module main

import os
import strings

fn new_int128_test_translator() C2V {
	return C2V{
		out:   strings.new_builder(256)
		outv:  os.join_path(os.temp_dir(), 'int128_test_out.v')
		types: {}
	}
}

fn test_int128_div_mod_and_float_cast_lowering() {
	mut translator := new_int128_test_translator()
	i128_type := AstJsonType{
		qualified:           '__int128'
		desugared_qualified: '__int128'
	}
	u128_type := AstJsonType{
		qualified:           'unsigned __int128'
		desugared_qualified: 'unsigned __int128'
	}
	lhs := Node{
		kind:            .decl_ref_expr
		ref_declaration: RefDeclarationNode{
			name: 'a'
		}
		ast_type:        i128_type
	}
	rhs := Node{
		kind:            .decl_ref_expr
		ref_declaration: RefDeclarationNode{
			name: 'b'
		}
		ast_type:        i128_type
	}
	div_node := Node{
		kind:     .binary_operator
		opcode:   '/'
		ast_type: i128_type
		inner:    [lhs, rhs]
	}
	assert translator.int128_expr(&div_node)
	assert translator.cur_out_line == 'c2v_i128_div(a, b)'
	assert translator.local_type_declarations.len == 1
	assert translator.local_type_declarations[0].contains('fn c2v_u128_divmod(')

	translator.cur_out_line = ''
	mod_node := Node{
		kind:     .binary_operator
		opcode:   '%'
		ast_type: u128_type
		inner:    [
			Node{
				kind:            .decl_ref_expr
				ref_declaration: RefDeclarationNode{
					name: 'ua'
				}
				ast_type:        u128_type
			},
			Node{
				kind:            .decl_ref_expr
				ref_declaration: RefDeclarationNode{
					name: 'ub'
				}
				ast_type:        u128_type
			},
		]
	}
	assert translator.int128_expr(&mod_node)
	assert translator.cur_out_line == 'c2v_u128_mod(ua, ub)'

	translator.cur_out_line = ''
	float_cast := Node{
		kind:      .c_style_cast_expr
		cast_kind: 'FloatingToIntegral'
		ast_type:  i128_type
		inner:     [
			Node{
				kind:     .floating_literal
				value:    '42.75'
				ast_type: AstJsonType{
					qualified:           'double'
					desugared_qualified: 'double'
				}
			},
		]
	}
	assert translator.int128_expr(&float_cast)
	assert translator.cur_out_line == 'c2v_i128_from_f64(f64(42.75))'

	translator.cur_out_line = ''
	rhs_cmp := Node{
		kind:     .binary_operator
		opcode:   '<'
		ast_type: AstJsonType{
			qualified:           'int'
			desugared_qualified: 'int'
		}
		inner:    [
			Node{
				kind:            .decl_ref_expr
				ref_declaration: RefDeclarationNode{
					name: 'x'
				}
				ast_type:        AstJsonType{
					qualified:           'int'
					desugared_qualified: 'int'
				}
			},
			lhs,
		]
	}
	assert translator.int128_expr(&rhs_cmp)
	assert translator.cur_out_line == 'c2v_i128_cmp(x, a) < 0'
}

fn test_int128_c_translation_compiles_and_executes() {
	os.chdir(@VMODROOT)!
	tmp_dir := os.join_path(os.temp_dir(), 'c2v_int128_e2e_${os.getpid()}')
	os.mkdir_all(tmp_dir)!
	defer {
		os.rmdir_all(tmp_dir) or {}
	}
	exe := os.join_path(tmp_dir, 'c2v' + $if windows { '.exe' } $else { '' })
	build := os.exec([@VEXE, '-o', exe, '.'])
	assert build.exit_code == 0, build.output

	c_file := os.join_path(tmp_dir, 'int128_prog.c')
	v_file := os.join_path(tmp_dir, 'int128_prog.v')
	prog_exe := os.join_path(tmp_dir, 'int128_prog' + $if windows { '.exe' } $else { '' })
	os.write_file(c_file, '#include <stdio.h>
#include <stdint.h>

int main(void) {
	unsigned __int128 a = ((unsigned __int128)1 << 70) + 123456789ULL;
	unsigned __int128 b = ((unsigned __int128)1 << 35) + 97ULL;
	unsigned __int128 q = a / b;
	unsigned __int128 r = a % b;
	unsigned __int128 recon = q * b + r;
	__int128 s1 = -((__int128)1 << 66) - 15;
	__int128 s2 = (__int128)7;
	__int128 sq = s1 / s2;
	__int128 sr = s1 % s2;
	__int128 srecon = sq * s2 + sr;
	__int128 from_d = (__int128)-1024.9;
	printf("%d %d %d\\n", recon == a ? 1 : 0, srecon == s1 ? 1 : 0, (int)from_d);
	return 0;
}
')!
	trans := os.exec([exe, c_file])
	assert trans.exit_code == 0, trans.output
	v_src := os.read_file(v_file)!
	assert v_src.contains('c2v_u128_div('), v_src
	assert v_src.contains('c2v_u128_mod('), v_src
	assert v_src.contains('c2v_i128_div('), v_src
	assert v_src.contains('c2v_i128_mod('), v_src
	assert v_src.contains('c2v_i128_from_f64('), v_src

	run_res := os.exec([@VEXE, '-o', prog_exe, v_file])
	assert run_res.exit_code == 0, run_res.output
	exec_res := os.exec([prog_exe])
	assert exec_res.exit_code == 0, exec_res.output
	assert exec_res.output.trim_space() == '1 1 -1024', exec_res.output
}
