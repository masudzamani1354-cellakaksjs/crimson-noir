#!/usr/bin/env python3
"""Windows 7 / 8 / 8.1 feasibility check of a built Windows app folder (static + delay imports, PE header versions).
    python tools/desktop/win_imports.py <folder with .exe/.dll>     (pip install pefile)
Lists each binary's imported DLLs and flags imported functions that do not exist before Windows 10 / 8.1 / 8, and the
PE subsystem version (the loader refuses an image whose MajorSubsystemVersion is newer than the running Windows).
Only static/delay imports are visible here: functions looked up at run time (GetProcAddress) are not.
"""
import pefile,glob,os,sys,collections
WIN10 = {'GetDpiForWindow','GetDpiForSystem','GetSystemMetricsForDpi','AdjustWindowRectExForDpi','SetThreadDpiAwarenessContext',
 'SetProcessDpiAwarenessContext','EnableNonClientDpiScaling','GetThreadDpiAwarenessContext','AreDpiAwarenessContextsEqual',
 'GetAwarenessFromDpiAwarenessContext','GetWindowDpiAwarenessContext','SetThreadDescription','GetThreadDescription','SystemParametersInfoForDpi',
 'VirtualAlloc2','MapViewOfFile3','CreatePseudoConsole','GetDpiForShellUIComponent','GetSystemDpiForProcess','IsValidDpiAwarenessContext',
 'SetDialogDpiChangeBehavior','GetDpiFromDpiAwarenessContext'}
WIN81 = {'GetDpiForMonitor','SetProcessDpiAwareness','GetProcessDpiAwareness','DiscardVirtualMemory','OfferVirtualMemory','ReclaimVirtualMemory','GetScaleFactorForMonitor'}
WIN8 = {'CreateFile2','GetSystemTimePreciseAsFileTime','WaitOnAddress','WakeByAddressSingle','WakeByAddressAll','PrefetchVirtualMemory',
 'RoGetActivationFactory','WindowsCreateString','RoInitialize','CopyFile2','GetCurrentPackageFullName','GetCurrentPackageId','CreateFileMappingFromApp',
 'GetOverlappedResultEx','GetCurrentThreadStackLimits','SetFileInformationByHandle_','GetPointerType','GetPointerInfo','RegisterPointerInputTarget','InitializeTouchInjection','GetPointerFrameInfo','EnableMouseInPointer','GetFirmwareType','GetProcessMitigationPolicy','SetProcessMitigationPolicy','CreateRemoteThreadEx_'}
d=sys.argv[1]
for f in sorted(glob.glob(d+'/*.dll')+glob.glob(d+'/*.exe')):
    pe=pefile.PE(f); oh=pe.OPTIONAL_HEADER
    dlls=collections.OrderedDict()
    for attr in ('DIRECTORY_ENTRY_IMPORT','DIRECTORY_ENTRY_DELAY_IMPORT'):
        for e in getattr(pe,attr,[]):
            n=e.dll.decode().lower(); fn=[i.name.decode() for i in e.imports if i.name]
            dlls[(n,'delay' if 'DELAY' in attr else 'static')]=fn
    hits10=[(d_,k,x) for (d_,k),fs in dlls.items() for x in fs if x in WIN10]
    hits81=[(d_,k,x) for (d_,k),fs in dlls.items() for x in fs if x in WIN81]
    hits8=[(d_,k,x) for (d_,k),fs in dlls.items() for x in fs if x in WIN8]
    if oh.MajorSubsystemVersion >= 10: print(f"   SUBSYSTEM {oh.MajorSubsystemVersion}.{oh.MinorSubsystemVersion}: {os.path.basename(f)} needs Windows 10 to load")
    print(f"== {os.path.basename(f)} machine={hex(pe.FILE_HEADER.Machine)} subsys={oh.MajorSubsystemVersion}.{oh.MinorSubsystemVersion} os={oh.MajorOperatingSystemVersion}.{oh.MinorOperatingSystemVersion}")
    print('   dlls:', ', '.join(f'{d_}{"*" if k=="delay" else ""}' for (d_,k) in dlls))
    if hits10: print('   WIN10-ONLY:', hits10)
    if hits81: print('   WIN8.1+:', hits81)
    if hits8: print('   WIN8+:', hits8)
