package game

import "core:fmt"
import "core:os"
import "core:time"
import "repo:godot/Netsync"
import "wire:codec"
import "wire:crypto"
import "wire:endpoint"
import "wire:inspect"
import "wire:meet"
import "wire:replay"
import "wire:token"
import "wire:transport"
import "wire:watch"

MAX_UNITS :: 128
SPEED :: 5
UNITS :: 0
max_conns :: 64
tick_rate :: 60
TICK_RATE :: tick_rate

Game :: struct {server: Netsync.Server, client: Netsync.Client, units: #soa[]Unit, move: Move}
game :: proc(p: rawptr) -> ^Game { return (^Game)(p) }

ep: endpoint.Endpoint
now_ns: i64
tick: u32
avatar: u32
monitors: Netsync.Monitors
recorder: inspect.Recorder

open_server :: proc(server_keypair: crypto.Keypair, cd: codec.Codec, max_n: [1]int, game: rawptr) {
	cd, max_n := cd, max_n
//@ docs/api/netsync.md 2 body
}

login_server :: proc(token_key: token.Key, server_public: crypto.Key, account_id: u64) {
	token_key := token_key
//@ docs/api/netsync.md 3 body
	fmt.println(text)
}

tokens_server :: proc(cfg: ^endpoint.Config, token_key: token.Key) {
//@ docs/api/netsync.md 4 body
}

tokens_client :: proc(text: string, server_addr: transport.Addr) {
//@ docs/api/netsync.md 5 body
}

rooms: meet.Client

rooms_host :: proc(meet_addr: transport.Addr, meet_public: crypto.Key) {
//@ docs/api/netsync.md 6 body
	if !ok { return }
}

rooms_join :: proc(typed: string, meet_addr: transport.Addr, meet_public: crypto.Key) {
//@ docs/api/netsync.md 7 body
	if !ok { return }
}

//@ docs/api/netsync.md 8 all

//@ docs/api/netsync.md 9 decls

server :: proc(players: []endpoint.Conn_Handle) {
//@ docs/api/netsync.md 9 body
	_ = ok
}

//@ docs/api/netsync.md 10 decls

client :: proc(cd: codec.Codec, max_n: [1]int, units: #soa[]Unit, move: Move) {
	cd, max_n, units, move := cd, max_n, units, move
//@ docs/api/netsync.md 10 body
}

//@ docs/api/netsync.md 11 decls

shot :: proc(server: Netsync.Server, conn: endpoint.Conn_Handle, target: u32) {
	server := server
//@ docs/api/netsync.md 11 body
}

//@ docs/api/netsync.md 12 decls

predict :: proc(client: Netsync.Client, move: Move, game: rawptr, drawn: #soa[]Unit) {
	client, move, drawn := client, move, drawn
//@ docs/api/netsync.md 12 body
}

//@ docs/api/netsync.md 13 decls

watching :: proc(server: Netsync.Server, conn: endpoint.Conn_Handle, enemy, pressed_at, near, buttons: u32, aim, eye: [3]f32, fresh: bool, past: #soa[]Unit) {
	server, past := server, past
//@ docs/api/netsync.md 13 body
}

clips :: proc(server: Netsync.Server, conn: endpoint.Conn_Handle, f: watch.Flag) {
	server := server
//@ docs/api/netsync.md 14 body
}

playback :: proc(cd: codec.Codec, max_n: [1]int, clip: []u8) {
	cd, max_n := cd, max_n
//@ docs/api/netsync.md 15 body
	_ = present
}

graphs :: proc(server: Netsync.Server) {
	server := server
//@ docs/api/netsync.md 16 body
}

recording :: proc(server: Netsync.Server) {
	server := server
//@ docs/api/netsync.md 17 body
}

message :: proc(server: Netsync.Server, e: ^endpoint.Endpoint, conn: endpoint.Conn_Handle) {
	server := server
//@ docs/api/netsync.md 18 body
}

interest :: proc(server: Netsync.Server, cd: codec.Codec, max_n: [1]int, src: [1]rawptr, positions: [][3]f32, conn: endpoint.Conn_Handle, eye: [3]f32, team: int, id, flag_id: u32) {
	server, cd, max_n, src := server, cd, max_n, src
//@ docs/api/netsync.md 19 body
	_, _ = cap, ok
}

interest_short :: proc(server: Netsync.Server, positions: [][3]f32, conn: endpoint.Conn_Handle, eye: [3]f32, team: int, id, objective_id: u32) {
	server := server
//@ docs/getting-started.md 10 body
}
