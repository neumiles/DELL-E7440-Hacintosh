/*
 * SSDT-PTSWAK-E7440.dsl
 * Minimal _PTS/_WAK wrapper for Dell Latitude E7440.
 * Split from SSDT-ACPIDBG.aml: keeps only the functional forwarding to
 * \ZPTS / \ZWAK (required by config ACPI->Patch _PTS->ZPTS, _WAK->ZWAK)
 * and removes all debug facilities (DBGX device, DBOR/DBID/DBDT,
 * WCMS/RCMS, serial port 0x70 markers, Debug prints, _TTS debug hook).
 * Semantics preserved verbatim from SSDT-ACPIDBG (_PTS NotSerialized calls
 * ZPTS unconditionally; _WAK Serialized returns ZWAK(Arg0)).
 * Compiled with iasl 20200925: 0 Errors, 0 Warnings, 0 Remarks; AML 80 bytes.
 */
DefinitionBlock ("", "SSDT", 2, "CUST", "PTSWAKE", 0x00000000)
{
    External (ZPTS, MethodObj)    // 1 Arguments
    External (ZWAK, MethodObj)    // 1 Arguments

    Method (_PTS, 1, NotSerialized)  // _PTS: Prepare To Sleep
    {
        ZPTS (Arg0)
    }

    Method (_WAK, 1, Serialized)  // _WAK: Wake
    {
        Return (ZWAK (Arg0))
    }
}
