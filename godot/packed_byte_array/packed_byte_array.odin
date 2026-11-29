// Short names for the PackedByteArray procs of package godot: `packed_byte_array.find(...)` is
// `godot.packed_byte_array_find(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package packed_byte_array

import "../../godot"

PackedByteArray :: godot.PackedByteArray

// The constructors, picked by the argument types: (), (PackedByteArray) or (Array).
new                            :: godot.packed_byte_array_new

append                         :: godot.packed_byte_array_append
append_array                   :: godot.packed_byte_array_append_array
bsearch                        :: godot.packed_byte_array_bsearch
bswap16                        :: godot.packed_byte_array_bswap16
bswap32                        :: godot.packed_byte_array_bswap32
bswap64                        :: godot.packed_byte_array_bswap64
clear                          :: godot.packed_byte_array_clear
compress                       :: godot.packed_byte_array_compress
count                          :: godot.packed_byte_array_count
decode_double                  :: godot.packed_byte_array_decode_double
decode_float                   :: godot.packed_byte_array_decode_float
decode_half                    :: godot.packed_byte_array_decode_half
decode_s16                     :: godot.packed_byte_array_decode_s16
decode_s32                     :: godot.packed_byte_array_decode_s32
decode_s64                     :: godot.packed_byte_array_decode_s64
decode_s8                      :: godot.packed_byte_array_decode_s8
decode_u16                     :: godot.packed_byte_array_decode_u16
decode_u32                     :: godot.packed_byte_array_decode_u32
decode_u64                     :: godot.packed_byte_array_decode_u64
decode_u8                      :: godot.packed_byte_array_decode_u8
decode_var                     :: godot.packed_byte_array_decode_var
decode_var_size                :: godot.packed_byte_array_decode_var_size
decompress                     :: godot.packed_byte_array_decompress
decompress_dynamic             :: godot.packed_byte_array_decompress_dynamic
destroy                        :: godot.packed_byte_array_destroy
duplicate                      :: godot.packed_byte_array_duplicate
encode_double                  :: godot.packed_byte_array_encode_double
encode_float                   :: godot.packed_byte_array_encode_float
encode_half                    :: godot.packed_byte_array_encode_half
encode_s16                     :: godot.packed_byte_array_encode_s16
encode_s32                     :: godot.packed_byte_array_encode_s32
encode_s64                     :: godot.packed_byte_array_encode_s64
encode_s8                      :: godot.packed_byte_array_encode_s8
encode_u16                     :: godot.packed_byte_array_encode_u16
encode_u32                     :: godot.packed_byte_array_encode_u32
encode_u64                     :: godot.packed_byte_array_encode_u64
encode_u8                      :: godot.packed_byte_array_encode_u8
encode_var                     :: godot.packed_byte_array_encode_var
erase                          :: godot.packed_byte_array_erase
fill                           :: godot.packed_byte_array_fill
find                           :: godot.packed_byte_array_find
get                            :: godot.packed_byte_array_get
get_string_from_ascii          :: godot.packed_byte_array_get_string_from_ascii
get_string_from_multibyte_char :: godot.packed_byte_array_get_string_from_multibyte_char
get_string_from_utf16          :: godot.packed_byte_array_get_string_from_utf16
get_string_from_utf32          :: godot.packed_byte_array_get_string_from_utf32
get_string_from_utf8           :: godot.packed_byte_array_get_string_from_utf8
get_string_from_wchar          :: godot.packed_byte_array_get_string_from_wchar
has                            :: godot.packed_byte_array_has
has_encoded_var                :: godot.packed_byte_array_has_encoded_var
hex_encode                     :: godot.packed_byte_array_hex_encode
insert                         :: godot.packed_byte_array_insert
is_empty                       :: godot.packed_byte_array_is_empty
push_back                      :: godot.packed_byte_array_push_back
remove_at                      :: godot.packed_byte_array_remove_at
resize                         :: godot.packed_byte_array_resize
reverse                        :: godot.packed_byte_array_reverse
rfind                          :: godot.packed_byte_array_rfind
set                            :: godot.packed_byte_array_set
size                           :: godot.packed_byte_array_size
slice                          :: godot.packed_byte_array_slice
sort                           :: godot.packed_byte_array_sort
to_color_array                 :: godot.packed_byte_array_to_color_array
to_float32_array               :: godot.packed_byte_array_to_float32_array
to_float64_array               :: godot.packed_byte_array_to_float64_array
to_int32_array                 :: godot.packed_byte_array_to_int32_array
to_int64_array                 :: godot.packed_byte_array_to_int64_array
to_vector2_array               :: godot.packed_byte_array_to_vector2_array
to_vector3_array               :: godot.packed_byte_array_to_vector3_array
to_vector4_array               :: godot.packed_byte_array_to_vector4_array
