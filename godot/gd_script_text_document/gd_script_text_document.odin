// Short names for the GDScriptTextDocument procs of package godot: `gd_script_text_document.codeLens(...)` is
// `godot.gd_script_text_document_codeLens(...)`. Each name is an alias resolved at compile time, so a call costs
// the same as the long name. This package imports godot; godot never imports it.
package gd_script_text_document

import "../../godot"

GDScriptTextDocument :: godot.GDScriptTextDocument

codeLens                     :: godot.gd_script_text_document_codeLens
colorPresentation            :: godot.gd_script_text_document_colorPresentation
completion                   :: godot.gd_script_text_document_completion
declaration                  :: godot.gd_script_text_document_declaration
definition                   :: godot.gd_script_text_document_definition
didChange                    :: godot.gd_script_text_document_didChange
didClose                     :: godot.gd_script_text_document_didClose
didOpen                      :: godot.gd_script_text_document_didOpen
didSave                      :: godot.gd_script_text_document_didSave
documentLink                 :: godot.gd_script_text_document_documentLink
documentSymbol               :: godot.gd_script_text_document_documentSymbol
foldingRange                 :: godot.gd_script_text_document_foldingRange
hover                        :: godot.gd_script_text_document_hover
nativeSymbol                 :: godot.gd_script_text_document_nativeSymbol
prepareRename                :: godot.gd_script_text_document_prepareRename
references                   :: godot.gd_script_text_document_references
rename                       :: godot.gd_script_text_document_rename
resolve                      :: godot.gd_script_text_document_resolve
show_native_symbol_in_editor :: godot.gd_script_text_document_show_native_symbol_in_editor
signatureHelp                :: godot.gd_script_text_document_signatureHelp
willSaveWaitUntil            :: godot.gd_script_text_document_willSaveWaitUntil
