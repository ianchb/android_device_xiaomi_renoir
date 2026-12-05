# Renoir tinycompress

These library sources and headers come from the ROM's `external/tinycompress`
at commit `7a3ded281c0068322b89eb49438308fa5f46dfa1`. Soong applies
`../tinycompress-capture.patch` at build time and builds the result as
`libtinycompress_renoir.so` for Renoir's 32-bit primary audio HAL.

To update, refresh the corresponding sources, headers, and NOTICE from the
chosen upstream revision. Check that the patch still applies and that the HAL
passes its ELF dependency check. Verify concurrent recording and Voice Match
enrollment on Renoir.
