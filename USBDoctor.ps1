# USB Doctor 1.1.1 - checks and repairs flash drives in one click
# FieldBuilt · by Ahmed Hassan · https://github.com/ahassan22

# ---------- run as administrator (repairs need it) ----------
$me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden `
            -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"")
    } catch { }
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$CorePath = Join-Path $PSScriptRoot 'USBDoctor.Core.ps1'
. $CorePath

$AppVersion   = "1.1.1"
$AppName      = "USB Doctor"
$ProfileUrl   = "https://github.com/ahassan22"
$LinkedInUrl  = "https://www.linkedin.com/in/ahmedhassan30/"
$ContactEmail = "ahassanccna@gmail.com"
$SettingsDir  = Join-Path $env:APPDATA 'USBDoctor'
$SettingsFile = Join-Path $SettingsDir 'settings.json'
$AssetsDir    = Join-Path $PSScriptRoot 'assets'
$IconPath     = Join-Path $AssetsDir 'usbdoctor.ico'
$LogoPath     = Join-Path $AssetsDir 'fieldbuilt-128.png'
$BackupFolder = 'FieldBuilt Flash Backups'
$BrandTeal    = [System.Drawing.Color]::FromArgb(15, 94, 89)
$BrandAmber   = [System.Drawing.Color]::FromArgb(217, 142, 4)
$BrandGray    = [System.Drawing.Color]::FromArgb(74, 90, 87)
$ColOk        = [System.Drawing.Color]::FromArgb(30, 130, 60)
$ColBad       = [System.Drawing.Color]::FromArgb(190, 40, 40)
$NoStopSteps  = @('st_wipe', 'st_format', 'st_fixing')     # steps that must not be cut halfway

# ---------- texts ----------
$T = @{
  en = @{
    title = "USB Doctor - FieldBuilt"; drive = "Flash drive:"; refresh = "Refresh"; backup = "Copy files"; nodrive = "No flash drive found. Plug one in."
    usage = "Where will you use this flash drive?"; pc = "Computer"; car = "Car / TV / Receiver"
    deep = "Deep test (finds fake capacity and measures speed; can take an hour or more)"
    infofile = "Add a small FieldBuilt info file to the flash drive"
    check = "Check and Fix"; stop = "Stop"; copy = "Copy report"; about = "About"; close = "Close"; fixnow = "Fix now"; cancel = "Cancel"
    ready = "Ready."; working = "Working... please do not unplug the flash drive."; done = "Done."
    stopping = "Stopping..."; stopping_wait = "This step cannot be interrupted. USB Doctor will stop as soon as it ends."
    st_reading = "Reading the flash drive..."; st_protect = "Checking write protection..."; st_layout = "Checking the flash drive's layout..."
    st_fs = "Checking the flash drive..."; st_usage = "Checking it suits where you will use it..."
    st_errors = "Looking for errors (can take a few minutes)..."; st_fixing = "Repairing errors (cannot be interrupted)..."
    st_virus = "Looking for the shortcut virus..."; st_write = "Testing that data is saved correctly..."
    st_wipe = "Cleaning the flash drive (cannot be interrupted)..."; st_format = "Formatting (cannot be interrupted)..."
    st_deep = "Deep test: {0}%"
    st_copy_scan = "Counting the files..."; st_copy = "Copying files: {0} of {1} (about {2} left)"
    sum_ok = "The flash drive is healthy. No problems found."; sum_fixed = "Problems were found and fixed. The flash drive is ready."
    sum_hw = "The flash drive is damaged inside (memory chip or controller). No program can repair this. Copy what you can from it and replace it."
    sum_left = "Some problems were not fixed. See the details below."; sum_cancel = "Stopped. Nothing was erased."
    sum_copy_ok = "Files copied."; sum_copy_part = "Only some files were copied. See the details below."; sum_copy_empty = "There are no files on the flash drive to copy."
    sum_prepare = "The flash drive was erased but could not be prepared. Unplug it, plug it back in and run USB Doctor again."
    sum_copy_nospace = "Not enough space on the computer to copy the files."
    sum_split = "Done. The flash drive is ready."
    split = "Split drive"; split_title = "Split the flash drive"; split_count = "Number of parts:"; split_one_hint = "1 = merge the whole flash drive into one part"
    split_car = "First part for the car (FAT32, up to 32 GB)"; split_fs = "Type of the data parts:"
    split_ntfs = "NTFS (best for Windows computers)"; split_exfat = "exFAT (also works on Mac and phones)"
    split_custom = "Set the sizes myself"; split_go = "Split now"; ok = "OK"; gb = "GB"
    split_note = "Car units, TVs and receivers usually read only the first part."
    col_part = "Part"; col_name = "Name"; col_type = "Type"; col_size = "Size"
    split_confirm = "{0} ({1})`n`nThe flash drive will become {2} part(s):`n{3}`n`nThis erases everything on it.`nIf there is anything important on it, press Cancel, then Copy files."
    split_sizes_title = "Part sizes"; split_part = "Part {0} - {1}:"; split_rest = "Part {0} - {1} takes the rest: {2}"
    split_too_big = "The sizes add up to more than the flash drive. Make them smaller."
    split_too_small = "Each part must be at least 100 MB."
    split_car_max = "The car part cannot be larger than 32 GB."
    ask_title = "The flash drive needs formatting"
    ask_body = "{0} ({1})`n`n{2}`n`nTo fix it, the flash drive must be formatted, and that erases everything on it.`nIf there is anything important on it, press Cancel, then Copy files."
    ask_body_unreadable = "{0} ({1})`n`n{2}`n`nTo fix it, the flash drive must be formatted, and that erases everything on it."
    copy_title = "Copy files"
    copy_ask = "The files on the flash drive (about {0}) will be copied to:`nDocuments > FieldBuilt Flash Backups`n`nContinue?"
    close_busy = "USB Doctor is still working. Stop and close? Nothing will be erased."
    close_format = "The flash drive is in the middle of formatting or repair. Closing now can leave it unusable until you run USB Doctor on it again. Close anyway?"
    r_uninit = "The flash drive is completely blank and not set up."
    r_nopart = "The flash drive is completely blank and not set up."
    r_raw = "Windows cannot read the flash drive."
    r_fserrors = "The flash drive has errors that could not be repaired."
    r_io = "Writing to the flash drive fails."
    r_car_fs = "The flash drive is not set up for a car or TV."
    r_car_size = "The flash drive is larger than car units can read, so it will be split into two parts."
    r_capacity = "Part of the flash drive's space is hidden."
    r_merge = "The flash drive is split into several parts. It will become one part with all its space."
    f_info_drive = "Flash drive: {0}, {1}"
    f_hw_gone = "The flash drive was disconnected."
    f_hw_nomedia = "The flash drive shows no space at all. Its memory chip is not responding."
    f_hw_tiny = "The flash drive shows only {0}. This usually means its controller (the chip that runs it) has failed."
    f_fix_online = "The flash drive was switched off in Windows. Switched it back on."
    f_bad_online = "The flash drive is switched off in Windows and could not be switched back on."
    f_fix_policy = "Windows was set to block writing to all flash drives. Removed that setting."
    f_fix_readonly = "Write protection was on. Turned it off."
    f_ok_writable = "Not write-protected."
    f_hw_readonly = "The flash drive stays write-protected. If it has a lock switch, slide it off. Otherwise the flash drive has locked itself because it is worn out."
    f_need_uninit = "The flash drive is completely blank and not set up. It needs formatting."
    f_need_nopart = "The flash drive is completely blank and not set up. It needs formatting."
    f_fix_letter = "The flash drive did not show in This PC. It shows now."
    f_need_raw = "Windows cannot read the flash drive. It needs formatting."
    f_ok_fs = "{0} No errors."
    f_fix_fs = "{0} Errors were found and repaired."
    f_need_fs = "{0} The flash drive has errors that could not be repaired. It needs formatting."
    f_chk_timeout = "{0} The error check took too long, so it was skipped."
    f_fix_virus = "{0} Shortcut virus removed ({1} harmful items deleted, {2} hidden files and folders brought back)."
    f_ok_virus = "No shortcut virus."
    f_ok_write = "Data is written and read back correctly."
    f_info_full = "The flash drive is almost full, so the write test was skipped."
    f_hw_mismatch = "Data written to the flash drive comes back different. The memory is failing or the flash drive is fake."
    f_need_io = "Writing to the flash drive failed. It needs formatting."
    f_need_car_fs = "The flash drive is not set up for a car or TV. It needs formatting."
    f_need_car_size = "The flash drive is larger than car units can read. It needs to be split."
    f_ok_car = "Ready for the car, TV and receiver."
    f_need_capacity = "Part of the space is hidden ({0} visible out of {1}). It needs formatting to get it back."
    f_ok_pc = "Ready for the computer."
    f_bad_prepare = "The flash drive could not be prepared ({0}). Unplug it, plug it back in and run USB Doctor again."
    f_test_error = "One test could not run because of an error in USB Doctor itself. This says nothing bad about the flash drive."
    f_copy_nospace = "Not enough space on the computer: the files need {0}, and only {1} is free. Free up space, then try again."
    f_fix_car_split = "Split into two parts: {0} for the car ({1}) and {2} for your files ({3})."
    f_fix_car_single = "Prepared for the car: {0} ({1})."
    f_need_merge = "The flash drive has {0} parts. For the computer it is better as one part with all its space."
    f_fix_rename = "The second part was renamed to {0}. Nothing was erased."
    f_fix_merge = "Merged into one part with all its space."
    f_fix_split = "Split into {0} parts:"
    f_fix_part = "{0} {1} ({2}, {3})"
    f_fix_pc = "Formatted for the computer, full size: {0} ({1})."
    f_ok_write_after = "{0} Tested after formatting: works correctly."
    f_hw_after = "{0} Still fails after formatting. The flash drive is damaged."
    f_ok_infofile = "Added FieldBuilt.txt to the flash drive."
    f_deep_skip = "Deep test skipped: the flash drive cannot be read."
    f_deep_ioerror = "Deep test: writing failed partway. The flash drive may be failing."
    f_deep_cancel = "Deep test stopped."
    f_deep_speed = "Speed: write {0} MB/s, read {1} MB/s."
    f_deep_ok = "Deep test passed: {0} of free space checked, all correct. The capacity is real."
    f_deep_fake = "FAKE CAPACITY: only about {0} really works, although it claims {1}. Do not store important files beyond that."
    f_deep_bad = "Deep test: {0} of space returned wrong data. Do not trust this flash drive with important files."
    f_ok_copy = "{0} files copied to: {1}"
    f_warn_copy = "{0} files copied, {1} could not be copied. The copies are in: {2}"
    f_copy_cancel = "Copying stopped, so the copy is incomplete. What was copied is in: {0}"
    f_copy_empty = "There are no files on the flash drive to copy."
    f_err_generic = "Unexpected error: {0}"
    report_head = "USB Doctor report"; log_head = "Log"
  }
  ar = @{
    title = "USB Doctor - فيلد بِلت"; drive = "الفلاشة:"; refresh = "تحديث"; backup = "نسخ الملفات"; nodrive = "لا توجد فلاشة متصلة. ركّب الفلاشة."
    usage = "أين ستستخدم الفلاشة؟"; pc = "الكمبيوتر"; car = "السيارة / التلفزيون / الرسيفر"
    deep = "فحص عميق (يكشف المساحة المزيفة ويقيس السرعة، وقد يستغرق ساعة أو أكثر)"
    infofile = "إضافة ملف تعريفي صغير من FieldBuilt إلى الفلاشة"
    check = "افحص وأصلح"; stop = "إيقاف"; copy = "نسخ التقرير"; about = "حول البرنامج"; close = "إغلاق"; fixnow = "أصلح الآن"; cancel = "إلغاء"
    ready = "جاهز."; working = "جارٍ العمل... لا تنزع الفلاشة."; done = "تم."
    stopping = "جارٍ الإيقاف..."; stopping_wait = "هذه الخطوة لا يمكن قطعها، وسيتوقف البرنامج فور انتهائها."
    st_reading = "قراءة الفلاشة..."; st_protect = "فحص الحماية ضد الكتابة..."; st_layout = "فحص تجهيز الفلاشة..."
    st_fs = "فحص الفلاشة..."; st_usage = "التأكد من مناسبتها لمكان الاستخدام..."
    st_errors = "البحث عن الأخطاء (قد يستغرق بضع دقائق)..."; st_fixing = "إصلاح الأخطاء (لا يمكن قطع هذه الخطوة)..."
    st_virus = "البحث عن فيروس الاختصارات..."; st_write = "اختبار حفظ البيانات..."
    st_wipe = "تنظيف الفلاشة (لا يمكن قطع هذه الخطوة)..."; st_format = "الفورمات (لا يمكن قطع هذه الخطوة)..."
    st_deep = "الفحص العميق: {0}%"
    st_copy_scan = "حصر الملفات..."; st_copy = "نسخ الملفات: {0} من {1} (متبقٍ نحو {2})"
    sum_ok = "الفلاشة سليمة، ولا توجد أي مشكلة."; sum_fixed = "وُجدت مشكلات وتم إصلاحها. الفلاشة جاهزة."
    sum_hw = "الفلاشة تالفة من الداخل (شريحة الذاكرة أو المتحكم)، ولا يمكن إصلاحها بأي برنامج. انسخ ما تستطيع منها واستبدلها."
    sum_left = "بقيت مشكلات لم تُصلح. راجع التفاصيل بالأسفل."; sum_cancel = "تم الإيقاف، ولم يُمسح أي شيء."
    sum_copy_ok = "تم نسخ الملفات."; sum_copy_part = "نُسخ جزء من الملفات فقط. راجع التفاصيل بالأسفل."; sum_copy_empty = "لا توجد ملفات على الفلاشة لنسخها."
    sum_prepare = "مُسحت الفلاشة لكن تعذّر تجهيزها. انزعها ثم ركّبها مرة أخرى، وشغّل البرنامج من جديد."
    sum_copy_nospace = "مساحة الكمبيوتر غير كافية لنسخ الملفات."
    sum_split = "تم. الفلاشة جاهزة."
    split = "تقسيم الفلاشة"; split_title = "تقسيم الفلاشة"; split_count = "عدد الأجزاء:"; split_one_hint = "1 = ضم الفلاشة كلها في جزء واحد"
    split_car = "الجزء الأول للسيارة (FAT32، حتى 32 جيجا)"; split_fs = "نوع أجزاء البيانات:"
    split_ntfs = "NTFS (الأفضل لكمبيوترات ويندوز)"; split_exfat = "exFAT (يعمل أيضًا على الماك والهواتف)"
    split_custom = "تحديد المساحات بنفسي"; split_go = "قسّم الآن"; ok = "موافق"; gb = "جيجا"
    split_note = "أجهزة السيارات والتلفزيون والرسيفر تقرأ غالبًا الجزء الأول فقط."
    col_part = "الجزء"; col_name = "الاسم"; col_type = "النوع"; col_size = "المساحة"
    split_confirm = "{0} ({1})`n`nستصبح الفلاشة بعدد أجزاء {2}:`n{3}`n`nوهذا سيمسح كل ما عليها.`nإن كان عليها شيء مهم، اضغط «إلغاء» ثم «نسخ الملفات»."
    split_sizes_title = "مساحات الأجزاء"; split_part = "الجزء {0} - {1}:"; split_rest = "الجزء {0} - {1} يأخذ الباقي: {2}"
    split_too_big = "مجموع المساحات أكبر من حجم الفلاشة. صغّرها."
    split_too_small = "يجب ألا يقل أي جزء عن 100 ميجا."
    split_car_max = "جزء السيارة لا يمكن أن يزيد على 32 جيجا."
    ask_title = "الفلاشة تحتاج إلى فورمات"
    ask_body = "{0} ({1})`n`n{2}`n`nلإصلاح الفلاشة يجب عمل فورمات لها، وهذا سيمسح كل ما عليها.`nإن كان عليها شيء مهم، اضغط «إلغاء» ثم «نسخ الملفات»."
    ask_body_unreadable = "{0} ({1})`n`n{2}`n`nلإصلاح الفلاشة يجب عمل فورمات لها، وهذا سيمسح كل ما عليها."
    copy_title = "نسخ الملفات"
    copy_ask = "سيتم نسخ ملفات الفلاشة (نحو {0}) إلى:`nالمستندات > FieldBuilt Flash Backups`n`nهل تريد المتابعة؟"
    close_busy = "البرنامج ما زال يعمل. هل تريد إيقافه والإغلاق؟ لن يُمسح أي شيء."
    close_format = "الفلاشة في منتصف الفورمات أو الإصلاح. الإغلاق الآن قد يتركها غير صالحة للاستخدام حتى تشغّل البرنامج عليها مرة أخرى. هل تريد الإغلاق؟"
    r_uninit = "الفلاشة فارغة تمامًا وغير مجهزة."
    r_nopart = "الفلاشة فارغة تمامًا وغير مجهزة."
    r_raw = "ويندوز لا يستطيع قراءة الفلاشة."
    r_fserrors = "في الفلاشة أخطاء لم يمكن إصلاحها."
    r_io = "فشل الكتابة على الفلاشة."
    r_car_fs = "الفلاشة غير مجهزة للسيارة أو التلفزيون."
    r_car_size = "الفلاشة أكبر مما تقرؤه أجهزة السيارات، لذلك ستُقسَّم إلى جزأين."
    r_capacity = "جزء من مساحة الفلاشة مخفي."
    r_merge = "الفلاشة مقسمة إلى أكثر من جزء، وستصبح جزءًا واحدًا بمساحتها كلها."
    f_info_drive = "الفلاشة: {0}، {1}"
    f_hw_gone = "انفصلت الفلاشة."
    f_hw_nomedia = "الفلاشة لا تُظهر أي مساحة. شريحة الذاكرة لا تستجيب."
    f_hw_tiny = "الفلاشة تُظهر {0} فقط، وهذا يعني غالبًا تلف المتحكم (الشريحة التي تدير الفلاشة)."
    f_fix_online = "كانت الفلاشة متوقفة في ويندوز، وتم تشغيلها."
    f_bad_online = "الفلاشة متوقفة في ويندوز، وتعذّر تشغيلها."
    f_fix_policy = "كان ويندوز مضبوطًا لمنع الكتابة على كل الفلاشات، وأُزيل هذا الإعداد."
    f_fix_readonly = "كانت الحماية ضد الكتابة مفعّلة، وتم إلغاؤها."
    f_ok_writable = "الفلاشة غير محمية ضد الكتابة."
    f_hw_readonly = "الفلاشة ما زالت محمية ضد الكتابة. إن كان بها مفتاح قفل فحرّكه. وإلا فقد قفلت نفسها لأنها استُهلكت."
    f_need_uninit = "الفلاشة فارغة تمامًا وغير مجهزة، وتحتاج إلى فورمات."
    f_need_nopart = "الفلاشة فارغة تمامًا وغير مجهزة، وتحتاج إلى فورمات."
    f_fix_letter = "لم تكن الفلاشة تظهر في This PC، وأصبحت تظهر الآن."
    f_need_raw = "ويندوز لا يستطيع قراءة الفلاشة، وتحتاج إلى فورمات."
    f_ok_fs = "{0} لا توجد أخطاء."
    f_fix_fs = "{0} وُجدت أخطاء وأُصلحت."
    f_need_fs = "{0} في الفلاشة أخطاء لم يمكن إصلاحها، وتحتاج إلى فورمات."
    f_chk_timeout = "{0} البحث عن الأخطاء استغرق وقتًا طويلًا جدًا، فتم تخطيه."
    f_fix_virus = "{0} أُزيل فيروس الاختصارات (حُذف {1} عنصر ضار، واستُعيد {2} ملف ومجلد مخفي)."
    f_ok_virus = "لا يوجد فيروس اختصارات."
    f_ok_write = "البيانات تُكتب وتُقرأ بشكل صحيح."
    f_info_full = "الفلاشة ممتلئة تقريبًا، فتم تخطي اختبار الكتابة."
    f_hw_mismatch = "البيانات المكتوبة على الفلاشة تعود مختلفة. الذاكرة تالفة أو الفلاشة مزيفة."
    f_need_io = "فشل الكتابة على الفلاشة، وتحتاج إلى فورمات."
    f_need_car_fs = "الفلاشة غير مجهزة للسيارة أو التلفزيون، وتحتاج إلى فورمات."
    f_need_car_size = "الفلاشة أكبر مما تقرؤه أجهزة السيارات، وتحتاج إلى تقسيم."
    f_ok_car = "جاهزة للسيارة والتلفزيون والرسيفر."
    f_need_capacity = "جزء من المساحة مخفي (الظاهر {0} من {1})، وتحتاج إلى فورمات لاستعادته."
    f_ok_pc = "جاهزة للكمبيوتر."
    f_bad_prepare = "تعذّر تجهيز الفلاشة ({0}). انزعها ثم ركّبها مرة أخرى، وشغّل البرنامج من جديد."
    f_test_error = "تعذّر إجراء أحد الاختبارات بسبب خطأ في البرنامج نفسه، وهذا لا يعني وجود مشكلة في الفلاشة."
    f_copy_nospace = "مساحة الكمبيوتر غير كافية: الملفات تحتاج إلى {0}، والمتاح {1} فقط. وفّر مساحة ثم حاول مرة أخرى."
    f_fix_car_split = "قُسّمت الفلاشة إلى جزأين: {0} للسيارة ({1})، و{2} لملفاتك ({3})."
    f_fix_car_single = "جُهّزت الفلاشة للسيارة: {0} ({1})."
    f_need_merge = "عدد أجزاء الفلاشة {0}، والأفضل للكمبيوتر أن تكون جزءًا واحدًا بمساحتها كلها."
    f_fix_rename = "تغيّر اسم الجزء الثاني إلى {0}، ولم يُمسح أي شيء."
    f_fix_merge = "ضُمّت الفلاشة في جزء واحد بمساحتها كلها."
    f_fix_split = "قُسّمت الفلاشة، وعدد أجزائها الآن {0}:"
    f_fix_part = "{0} {1} ({2}، {3})"
    f_fix_pc = "عُملت فورمات للكمبيوتر بالمساحة الكاملة: {0} ({1})."
    f_ok_write_after = "{0} اختُبرت بعد الفورمات وتعمل بشكل صحيح."
    f_hw_after = "{0} ما زالت تفشل بعد الفورمات. الفلاشة تالفة."
    f_ok_infofile = "أُضيف الملف FieldBuilt.txt إلى الفلاشة."
    f_deep_skip = "تم تخطي الفحص العميق: الفلاشة غير مقروءة."
    f_deep_ioerror = "الفحص العميق: فشلت الكتابة في منتصف الاختبار. قد تكون الفلاشة على وشك التلف."
    f_deep_cancel = "أُوقف الفحص العميق."
    f_deep_speed = "السرعة: كتابة {0} ميجا/ث، وقراءة {1} ميجا/ث."
    f_deep_ok = "نجح الفحص العميق: فُحصت {0} من المساحة الفارغة وكلها سليمة. المساحة حقيقية."
    f_deep_fake = "مساحة مزيفة: الذي يعمل فعلًا نحو {0} فقط، رغم أنها تُظهر {1}. لا تحفظ عليها ملفات مهمة بعد هذا الحد."
    f_deep_bad = "الفحص العميق: {0} من المساحة أعادت بيانات خاطئة. لا تعتمد على هذه الفلاشة للملفات المهمة."
    f_ok_copy = "نُسخ {0} ملف إلى: {1}"
    f_warn_copy = "نُسخ {0} ملف، وتعذّر نسخ {1}. المنسوخ موجود في: {2}"
    f_copy_cancel = "أُوقف النسخ، فالنسخة ناقصة. المنسوخ موجود في: {0}"
    f_copy_empty = "لا توجد ملفات على الفلاشة لنسخها."
    f_err_generic = "خطأ غير متوقع: {0}"
    report_head = "تقرير USB Doctor"; log_head = "السجل"
  }
}
function S([string]$k) { $v = $T[$script:lang][$k]; if ($null -eq $v) { $v = $T['en'][$k] }; if ($null -eq $v) { return $k }; return $v }

function Format-Duration([double]$sec) {
    $t = [TimeSpan]::FromSeconds([Math]::Max(0, [Math]::Round($sec)))
    if ($t.TotalHours -ge 1) { return ('{0}:{1:D2}:{2:D2}' -f [int][Math]::Floor($t.TotalHours), $t.Minutes, $t.Seconds) }
    return ('{0}:{1:D2}' -f $t.Minutes, $t.Seconds)
}

# ---------- settings ----------
$settings = @{ lang = 'ar'; mode = 'pc' }
try { if (Test-Path $SettingsFile) { $j = Get-Content $SettingsFile -Raw | ConvertFrom-Json; if ($j.lang) { $settings.lang = $j.lang }; if ($j.mode) { $settings.mode = $j.mode } } } catch { }
$script:lang = $settings.lang
function Save-Settings {
    try {
        if (-not (Test-Path $SettingsDir)) { New-Item -ItemType Directory -Path $SettingsDir | Out-Null }
        @{ lang = $script:lang; mode = $(if ($rbCar.Checked) { 'car' } else { 'pc' }) } | ConvertTo-Json | Set-Content -Path $SettingsFile -Encoding UTF8
    } catch { }
}

# ---------- window ----------
$font = New-Object System.Drawing.Font("Segoe UI", 10)
$form = New-Object System.Windows.Forms.Form
$form.ClientSize = New-Object System.Drawing.Size(628, 624)
$form.StartPosition = "CenterScreen"; $form.FormBorderStyle = "FixedDialog"; $form.MaximizeBox = $false; $form.Font = $font
if (Test-Path $IconPath) { try { $form.Icon = New-Object System.Drawing.Icon($IconPath) } catch { } }

function New-Ctl([string]$type, [int]$x, [int]$y, [int]$w, [int]$h) {
    $c = New-Object "System.Windows.Forms.$type"
    $c.Location = New-Object System.Drawing.Point($x, $y)
    if ($w -gt 0) { $c.Size = New-Object System.Drawing.Size($w, $h) } else { $c.AutoSize = $true }
    return $c
}

$lblName = New-Ctl 'Label' 16 10 0 0
$lblName.Text = "USB Doctor"; $lblName.RightToLeft = 'No'
$lblName.Font = New-Object System.Drawing.Font("Segoe UI", 16, [System.Drawing.FontStyle]::Bold); $lblName.ForeColor = $BrandTeal
$btnEn = New-Ctl 'Button' 524 12 44 28; $btnEn.Text = "EN"; $btnEn.FlatStyle = 'Flat'
$btnAr = New-Ctl 'Button' 568 12 44 28; $btnAr.Text = "ع"; $btnAr.FlatStyle = 'Flat'

$lblDrive = New-Ctl 'Label' 16 58 0 0
$cmbDrive = New-Ctl 'ComboBox' 16 82 236 28; $cmbDrive.DropDownStyle = 'DropDownList'; $cmbDrive.RightToLeft = 'No'; $cmbDrive.DropDownWidth = 596
$btnRefresh = New-Ctl 'Button' 258 80 88 30
$btnBackup = New-Ctl 'Button' 352 80 126 30
$btnSplit = New-Ctl 'Button' 484 80 128 30

$grpUse = New-Ctl 'GroupBox' 16 122 596 60
$rbPc  = New-Ctl 'RadioButton' 16 24 0 0
$rbCar = New-Ctl 'RadioButton' 260 24 0 0
$grpUse.Controls.AddRange(@($rbPc, $rbCar))

$chkDeep = New-Ctl 'CheckBox' 18 192 594 24
$chkInfo = New-Ctl 'CheckBox' 18 218 594 24

$btnCheck = New-Ctl 'Button' 16 252 230 46
$btnCheck.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
$btnCheck.BackColor = $BrandTeal; $btnCheck.ForeColor = [System.Drawing.Color]::White; $btnCheck.FlatStyle = 'Flat'
$btnStop = New-Ctl 'Button' 256 252 120 46; $btnStop.Visible = $false
$btnStop.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold); $btnStop.ForeColor = $ColBad

$bar = New-Ctl 'ProgressBar' 16 308 596 14; $bar.Style = 'Marquee'; $bar.Visible = $false
$lblStatus = New-Ctl 'Label' 16 326 596 44

$lblSummary = New-Ctl 'Label' 16 372 596 50
$lblSummary.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)

$rtb = New-Ctl 'RichTextBox' 16 424 596 140
$rtb.ReadOnly = $true; $rtb.BackColor = [System.Drawing.Color]::White; $rtb.BorderStyle = 'FixedSingle'

$lblBrand = New-Ctl 'Label' 16 580 0 0
$lblBrand.Text = "FieldBuilt · by Ahmed Hassan"; $lblBrand.RightToLeft = 'No'
$lblBrand.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold); $lblBrand.ForeColor = $BrandTeal
$btnCopy = New-Ctl 'Button' 352 574 130 32
$btnAbout = New-Ctl 'Button' 492 574 120 32

$form.Controls.AddRange(@($lblName, $btnEn, $btnAr, $lblDrive, $cmbDrive, $btnRefresh, $btnBackup, $btnSplit, $grpUse, $chkDeep, $chkInfo,
                          $btnCheck, $btnStop, $bar, $lblStatus, $lblSummary, $rtb, $lblBrand, $btnCopy, $btnAbout))

function Get-MsgOptions {
    if ($script:lang -eq 'ar') { return ([System.Windows.Forms.MessageBoxOptions]::RtlReading -bor [System.Windows.Forms.MessageBoxOptions]::RightAlign) }
    return [System.Windows.Forms.MessageBoxOptions]0
}
function Show-Msg([string]$text, [string]$title, [string]$buttons, [string]$icon, $Owner = $null) {
    $o = $(if ($Owner) { $Owner } else { $form })
    return [System.Windows.Forms.MessageBox]::Show([System.Windows.Forms.IWin32Window]$o, [string]$text, [string]$title,
        [System.Windows.Forms.MessageBoxButtons]$buttons, [System.Windows.Forms.MessageBoxIcon]$icon,
        [System.Windows.Forms.MessageBoxDefaultButton]::Button1, [System.Windows.Forms.MessageBoxOptions](Get-MsgOptions))
}

# ---------- report ----------
$script:findings = New-Object System.Collections.ArrayList
$script:summaryKey = ''
$script:runStart = ''
function Get-FindingText($fd) {
    $fmt = S ('f_' + $fd.Key)
    try { return ($fmt -f @($fd.Args)) } catch { return $fmt }
}
function Show-Report {
    $rtb.Clear()
    $rtb.RightToLeft = $(if ($script:lang -eq 'ar') { 'Yes' } else { 'No' })
    foreach ($fd in $script:findings) {
        switch ($fd.Status) {
            'ok'    { $mark = [string][char]0x2714; $col = $ColOk }
            'fixed' { $mark = [string][char]0x2714; $col = $BrandTeal }
            'warn'  { $mark = '!';                  $col = $BrandAmber }
            'bad'   { $mark = [string][char]0x2716; $col = $ColBad }
            default { $mark = [string][char]0x2022; $col = $BrandGray }
        }
        $rtb.SelectionStart = $rtb.TextLength; $rtb.SelectionColor = $col
        $rtb.AppendText($mark + '  ' + (Get-FindingText $fd) + "`n")
    }
    if ($script:summaryKey) {
        $lblSummary.Text = S $script:summaryKey
        switch ($script:summaryKey) {
            'sum_ok'        { $lblSummary.ForeColor = $ColOk }
            'sum_copy_ok'   { $lblSummary.ForeColor = $ColOk }
            'sum_split'     { $lblSummary.ForeColor = $ColOk }
            'sum_fixed'     { $lblSummary.ForeColor = $BrandTeal }
            'sum_hw'        { $lblSummary.ForeColor = $ColBad }
            'sum_left'      { $lblSummary.ForeColor = $BrandAmber }
            'sum_prepare'   { $lblSummary.ForeColor = $ColBad }
            'sum_copy_nospace' { $lblSummary.ForeColor = $ColBad }
            'sum_copy_part' { $lblSummary.ForeColor = $BrandAmber }
            default         { $lblSummary.ForeColor = $BrandGray }
        }
    } else { $lblSummary.Text = '' }
}
function Get-ReportText {
    $lines = @((S 'report_head') + " $AppVersion - " + (Get-Date -Format 'yyyy-MM-dd HH:mm'), '')
    if ($script:summaryKey) { $lines += (S $script:summaryKey); $lines += '' }
    foreach ($fd in $script:findings) {
        $tag = switch ($fd.Status) { 'ok' { '[OK]' } 'fixed' { '[FIXED]' } 'warn' { '[!]' } 'bad' { '[X]' } default { '[i]' } }
        $lines += ($tag + ' ' + (Get-FindingText $fd))
    }
    # the timed log of this run, so a slow or stuck step can be found
    if ($script:runStart) {
        try {
            $log = @(Get-Content -Path $script:LogFile -Encoding UTF8 -ErrorAction Stop | Where-Object { $_.Length -ge 19 -and $_.Substring(0, 19) -ge $script:runStart })
            if ($log.Count -gt 0) { $lines += ''; $lines += ('--- ' + (S 'log_head') + ' ---'); $lines += $log }
        } catch { }
    }
    $lines += ''; $lines += 'USB Doctor · FieldBuilt by Ahmed Hassan'
    $lines += $ContactEmail; $lines += $ProfileUrl; $lines += $LinkedInUrl
    return ($lines -join "`r`n")
}

# ---------- drive list ----------
$script:drives = @()
$script:signature = ''
$script:busy = $false
function Get-DriveLabel($d) {
    $sz = Format-Size $d.Size
    $parts = @()
    if ($d.Letters) { $parts += $d.Letters }
    $parts += $d.Model
    $parts += $sz
    if ($d.FileSystems) { $parts += $d.FileSystems }
    return ($parts -join '  ·  ')
}
function Get-SelectedDrive {
    if ($cmbDrive.SelectedIndex -ge 0 -and $cmbDrive.SelectedIndex -lt $script:drives.Count) { return $script:drives[$cmbDrive.SelectedIndex] }
    return $null
}
function Test-Readable($d) {
    if (-not $d -or -not $d.Letters) { return $false }
    foreach ($fs in ([string]$d.FileSystems -split ',\s*')) { if ($fs -and $fs -ne 'RAW' -and $fs -ne 'Unknown') { return $true } }
    return $false
}
function Update-BackupButton {
    $btnBackup.Enabled = (-not $script:busy) -and (Test-Readable (Get-SelectedDrive))
    $btnSplit.Enabled = (-not $script:busy) -and ($null -ne (Get-SelectedDrive))
}
function Update-Drives([switch]$PreferNewest) {
    $old = @($script:drives | ForEach-Object { $_.UniqueId })
    $keep = $null
    $sel = Get-SelectedDrive; if ($sel) { $keep = $sel.UniqueId }
    $script:drives = @(Get-UsbDrives)
    $cmbDrive.Items.Clear()
    if ($script:drives.Count -eq 0) {
        [void]$cmbDrive.Items.Add((S 'nodrive')); $cmbDrive.SelectedIndex = 0; $btnCheck.Enabled = $false; Update-BackupButton; return
    }
    foreach ($d in $script:drives) { [void]$cmbDrive.Items.Add((Get-DriveLabel $d)) }
    $btnCheck.Enabled = -not $script:busy
    # a drive that was not there before was just plugged in: select it
    $new = @($script:drives | Where-Object { $old -notcontains $_.UniqueId })
    $pick = -1
    if ($new.Count -gt 0 -and -not $PreferNewest) { $pick = [array]::IndexOf($script:drives, ($new | Select-Object -Last 1)) }
    elseif ($keep -and -not $PreferNewest) { for ($i = 0; $i -lt $script:drives.Count; $i++) { if ($script:drives[$i].UniqueId -eq $keep) { $pick = $i } } }
    if ($pick -lt 0) {
        # the most recently plugged-in drive (by Windows' arrival time; fall back to the highest disk number)
        $best = $script:drives | Sort-Object -Property @{ Expression = { $_.Arrival } }, @{ Expression = { $_.Number } } | Select-Object -Last 1
        $pick = [array]::IndexOf($script:drives, $best)
    }
    if ($pick -lt 0) { $pick = 0 }
    $cmbDrive.SelectedIndex = $pick
    Update-BackupButton
}

# ---------- language ----------
function Set-Language([string]$lang) {
    $script:lang = $lang
    $rtl = ($lang -eq 'ar')
    $form.SuspendLayout()
    $form.RightToLeft = $(if ($rtl) { 'Yes' } else { 'No' }); $form.RightToLeftLayout = $rtl
    $form.Text = S 'title'
    $lblDrive.Text = S 'drive'; $btnRefresh.Text = S 'refresh'; $btnBackup.Text = S 'backup'; $btnSplit.Text = S 'split'
    $grpUse.Text = S 'usage'; $rbPc.Text = S 'pc'; $rbCar.Text = S 'car'
    $chkDeep.Text = S 'deep'; $chkInfo.Text = S 'infofile'
    $btnCheck.Text = S 'check'; $btnStop.Text = S 'stop'; $btnCopy.Text = S 'copy'; $btnAbout.Text = S 'about'
    if (-not $script:busy) { $lblStatus.Text = S 'ready' }
    foreach ($b in @($btnEn, $btnAr)) { $b.BackColor = [System.Drawing.Color]::White; $b.ForeColor = $BrandTeal; $b.FlatAppearance.BorderColor = $BrandTeal }
    $active = if ($rtl) { $btnAr } else { $btnEn }
    $active.BackColor = $BrandTeal; $active.ForeColor = [System.Drawing.Color]::White
    if ($script:drives.Count -eq 0 -and $cmbDrive.Items.Count -eq 1) { $cmbDrive.Items[0] = (S 'nodrive') }
    Show-Report
    $form.ResumeLayout()
}

# ---------- background work ----------
$script:sync = [hashtable]::Synchronized(@{})
$script:ps = $null; $script:handle = $null; $script:phase = ''
$script:target = $null
$script:stopping = $false
$script:lastStep = ''
$script:stepWatch = New-Object System.Diagnostics.Stopwatch
function Start-Phase([string]$phase, [scriptblock]$body, [hashtable]$params) {
    $script:sync.Clear(); $script:sync.Step = ''; $script:sync.Progress = -1; $script:sync.Cancel = $false
    $script:sync.CopyDone = [double]0; $script:sync.CopyTotal = [double]0
    $script:lastStep = ''; $script:stepWatch.Restart()
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync', $script:sync)
    $rs.SessionStateProxy.SetVariable('CorePath', $CorePath)
    foreach ($k in $params.Keys) { $rs.SessionStateProxy.SetVariable($k, $params[$k]) }
    $script:ps = [powershell]::Create(); $script:ps.Runspace = $rs
    # "Stop" makes the engine throw FB_CANCEL between steps; it comes back here as a normal result
    $wrapped = ". `$CorePath`ntry {`n" + $body.ToString() + "`n} catch {`n" +
        "  if (`$_.Exception.Message -eq 'FB_CANCEL') { @{ Cancelled = `$true; Findings = @() } }`n" +
        "  else { Write-FBLog ('error: ' + `$_.Exception.Message); throw }`n}"
    [void]$script:ps.AddScript($wrapped)
    $script:phase = $phase
    Write-FBLog ("phase " + $phase + " started")
    $script:handle = $script:ps.BeginInvoke()
    $poll.Start()
}
function Set-Busy([bool]$b) {
    $script:busy = $b
    $btnCheck.Enabled = (-not $b) -and ($script:drives.Count -gt 0)
    $cmbDrive.Enabled = -not $b; $btnRefresh.Enabled = -not $b; $grpUse.Enabled = -not $b
    $chkDeep.Enabled = -not $b; $chkInfo.Enabled = -not $b; $btnEn.Enabled = -not $b; $btnAr.Enabled = -not $b
    $bar.Visible = $b
    $btnStop.Visible = $b; $btnStop.Enabled = $b
    if ($b) { $script:stopping = $false; $bar.Style = 'Marquee' } else { $lblStatus.Text = S 'done' }
    Update-BackupButton
}
function Add-Findings($list) { foreach ($x in @($list)) { if ($x) { [void]$script:findings.Add($x) } } }
function Get-ModeKey { if ($rbCar.Checked) { return 'car' } else { return 'pc' } }

function Start-Run([string]$what) {
    $script:target = Get-SelectedDrive
    if (-not $script:target) { return $false }
    $script:findings.Clear(); $script:summaryKey = ''; Show-Report
    $script:runStart = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $script:runKind = $what
    $t = $script:target
    Write-FBLog ("=== USB Doctor ${AppVersion}: $what | disk " + $t.Number + " | " + $t.Model + " | " + (Format-Size $t.Size) + " | " + $t.Letters + " | " + $t.FileSystems + " | mode " + (Get-ModeKey))
    Set-Busy $true
    $lblStatus.Text = S 'working'
    return $true
}

function Finish-All([string]$summary, [switch]$NoInfoFile) {
    if (-not $summary) {
        $hasBad = @($script:findings | Where-Object { $_.Status -eq 'bad' }).Count -gt 0
        $hasWarn = @($script:findings | Where-Object { $_.Status -eq 'warn' }).Count -gt 0
        $hasFix = @($script:findings | Where-Object { $_.Status -eq 'fixed' }).Count -gt 0
        if ($hasBad -or $hasWarn) { $summary = 'sum_left' }
        elseif ($script:runKind -eq 'split') { $summary = 'sum_split' }
        elseif ($hasFix) { $summary = 'sum_fixed' } else { $summary = 'sum_ok' }
    }
    if (-not $NoInfoFile -and $summary -ne 'sum_hw' -and $summary -ne 'sum_cancel' -and $chkInfo.Checked -and $script:target) {
        if (Write-FieldBuiltInfo $script:target.Number) { Add-Findings (New-Finding 'ok_infofile' 'info') }
    }
    Write-FBLog ("finished: " + $summary)
    $script:summaryKey = $summary
    Show-Report
    Set-Busy $false
    Update-Drives
}

function Start-DeepOrFinish {
    if ($chkDeep.Checked -and -not $script:stopping) {
        $bar.Style = 'Continuous'; $bar.Value = 0
        Start-Phase 'deep' { Invoke-DeepTest $Number $UniqueId $Sync } @{ Number = $script:target.Number; UniqueId = $script:target.UniqueId }
    } else { Finish-All '' }
}

# The one question before erasing: [Fix now] [Cancel]. Cancel is the default.
function Ask-Format([string]$msg, [string]$Title = '') {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = $(if ($Title) { $Title } else { S 'ask_title' }); $dlg.Font = $font
    $dlg.FormBorderStyle = 'FixedDialog'; $dlg.StartPosition = 'CenterParent'; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false; $dlg.BackColor = [System.Drawing.Color]::White
    if ($form.Icon) { $dlg.Icon = $form.Icon }
    $rtl = ($script:lang -eq 'ar')
    $dlg.RightToLeft = $(if ($rtl) { 'Yes' } else { 'No' }); $dlg.RightToLeftLayout = $rtl
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $msg; $lbl.AutoSize = $false; $lbl.Font = $font
    $h = $lbl.GetPreferredSize((New-Object System.Drawing.Size(440, 0))).Height
    $lbl.Size = New-Object System.Drawing.Size(440, ($h + 6)); $lbl.Location = New-Object System.Drawing.Point(20, 20)
    $y = 20 + $lbl.Height + 18
    $go = New-Object System.Windows.Forms.Button
    $go.Text = S 'fixnow'; $go.Size = New-Object System.Drawing.Size(140, 36); $go.Location = New-Object System.Drawing.Point(170, $y)
    $go.BackColor = $BrandAmber; $go.ForeColor = [System.Drawing.Color]::White; $go.FlatStyle = 'Flat'
    $go.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold); $go.DialogResult = 'OK'
    $no = New-Object System.Windows.Forms.Button
    $no.Text = S 'cancel'; $no.Size = New-Object System.Drawing.Size(140, 36); $no.Location = New-Object System.Drawing.Point(320, $y); $no.DialogResult = 'Cancel'
    $dlg.Controls.AddRange(@($lbl, $go, $no)); $dlg.CancelButton = $no
    $dlg.ClientSize = New-Object System.Drawing.Size(480, ($y + 36 + 18))
    $dlg.Add_Shown({ $no.Focus() })
    $r = $dlg.ShowDialog($form)
    $dlg.Dispose()
    return ($r -eq 'OK')
}

function On-PhaseDone($result) {
    if ($result.Cancelled -and $script:phase -ne 'copy') {
        Add-Findings $result.Findings; Finish-All 'sum_cancel' -NoInfoFile; return
    }
    switch ($script:phase) {
        'check' {
            Add-Findings $result.Findings; Show-Report
            $st = $result.State
            if ($st.Hardware) { Finish-All 'sum_hw'; return }
            if ($script:stopping) { Finish-All 'sum_cancel' -NoInfoFile; return }
            if ($st.NeedsFormat) {
                $reason = S ('r_' + $st.FormatReason)
                $key = $(if ($st.Readable) { 'ask_body' } else { 'ask_body_unreadable' })
                $msg = (S $key) -f $script:target.Model, (Format-Size $script:target.Size), $reason
                $script:stepWatch.Stop()
                if (-not (Ask-Format $msg)) { Write-FBLog 'format declined'; Finish-All 'sum_cancel' -NoInfoFile; return }
                Write-FBLog 'format accepted'
                $btnStop.Enabled = $true
                Start-Phase 'rebuild' { Invoke-Rebuild $Number $UniqueId $Mode $Sync } @{
                    Number = $script:target.Number; UniqueId = $script:target.UniqueId; Mode = (Get-ModeKey) }
                return
            }
            Start-DeepOrFinish
        }
        'rebuild' {
            # the warnings that led to the format are now resolved
            foreach ($x in @($script:findings)) { if ($x.Status -eq 'warn' -and $x.Key -like 'need_*') { $x.Status = 'info' } }
            Add-Findings $result.Findings; Show-Report
            if ($result.State.Hardware) { Finish-All 'sum_hw'; return }
            if ($result.State.Failed) { Finish-All 'sum_prepare' -NoInfoFile; return }
            Start-DeepOrFinish
        }
        'deep' {
            Add-Findings $result.Findings
            if (@($result.Findings | Where-Object { $_.Status -eq 'bad' }).Count -gt 0) { Finish-All 'sum_left' } else { Finish-All '' }
        }
        'copy' {
            Add-Findings $result.Findings
            $hasWarn = @($result.Findings | Where-Object { $_.Status -ne 'ok' -and $_.Status -ne 'info' }).Count -gt 0
            if ($result.Copied -gt 0 -and $result.Dest -and (Test-Path -LiteralPath $result.Dest)) {
                try { Start-Process explorer.exe -ArgumentList ('"' + $result.Dest + '"') } catch { }
            }
            if ($result.NoSpace) { Finish-All 'sum_copy_nospace' -NoInfoFile }
            elseif ($result.Cancelled) { Finish-All 'sum_cancel' -NoInfoFile }
            elseif ($result.Copied -eq 0 -and @($result.Findings | Where-Object { $_.Key -eq 'copy_empty' }).Count -gt 0) { Finish-All 'sum_copy_empty' -NoInfoFile }
            elseif ($hasWarn) { Finish-All 'sum_copy_part' -NoInfoFile }
            else { Finish-All 'sum_copy_ok' -NoInfoFile }
        }
    }
}

$poll = New-Object System.Windows.Forms.Timer
$poll.Interval = 250
$poll.Add_Tick({
    $step = [string]$script:sync.Step
    if ($step -ne $script:lastStep) { $script:lastStep = $step; $script:stepWatch.Restart() }
    $line = ''
    if ($script:phase -eq 'deep' -and $script:sync.Progress -ge 0) {
        $bar.Value = [Math]::Min(100, [Math]::Max(0, [int]$script:sync.Progress))
        $line = (S 'st_deep') -f $script:sync.Progress
    } elseif ($script:phase -eq 'copy' -and $step -eq 'st_copy' -and [double]$script:sync.CopyTotal -gt 0) {
        $doneB = [double]$script:sync.CopyDone; $tot = [double]$script:sync.CopyTotal
        if ($bar.Style -ne 'Continuous') { $bar.Style = 'Continuous' }
        $bar.Value = [Math]::Min(100, [int](100.0 * $doneB / $tot))
        $secs = $script:stepWatch.Elapsed.TotalSeconds
        $left = '...'; if ($doneB -gt 0 -and $secs -gt 3) { $left = Format-Duration ($secs * ($tot - $doneB) / $doneB) }
        $line = (S 'st_copy') -f (Format-Size $doneB), (Format-Size $tot), $left
    } elseif ($step) { $line = S $step }
    $first = S 'working'
    if ($script:stopping) { $first = $(if ($NoStopSteps -contains $step) { S 'stopping_wait' } else { S 'stopping' }) }
    if ($line) { $lblStatus.Text = $first + "`n" + $line + "   (" + (Format-Duration $script:stepWatch.Elapsed.TotalSeconds) + ")" }
    else { $lblStatus.Text = $first }

    if ($script:handle -and $script:handle.IsCompleted) {
        $poll.Stop()
        $result = $null; $err = $null
        try { $out = $script:ps.EndInvoke($script:handle); if ($out.Count -gt 0) { $result = $out[$out.Count - 1] } } catch { $err = $_.Exception.Message }
        if (-not $err -and $script:ps.Streams.Error.Count -gt 0 -and -not $result) { $err = [string]$script:ps.Streams.Error[0] }
        try { $script:ps.Runspace.Close(); $script:ps.Dispose() } catch { }
        $script:handle = $null
        if (-not $result) {
            Add-Findings (New-Finding 'err_generic' 'bad' @($(if ($err) { $err } else { 'unknown error' })))
            Finish-All 'sum_left' -NoInfoFile; return
        }
        On-PhaseDone $result
    }
})

# ---------- about ----------
function Show-About {
    $about = New-Object System.Windows.Forms.Form
    $about.Text = S 'about'
    $about.StartPosition = "CenterParent"; $about.FormBorderStyle = "FixedDialog"
    $about.MaximizeBox = $false; $about.MinimizeBox = $false; $about.ShowInTaskbar = $false
    $about.BackColor = [System.Drawing.Color]::White; $about.Font = $font
    if ($form.Icon) { $about.Icon = $form.Icon }
    $y = 18
    if (Test-Path $LogoPath) {
        $pic = New-Object System.Windows.Forms.PictureBox
        $pic.Image = [System.Drawing.Image]::FromFile($LogoPath); $pic.SizeMode = "Zoom"
        $pic.Size = New-Object System.Drawing.Size(96, 96); $pic.Location = New-Object System.Drawing.Point(134, $y)
        $about.Controls.Add($pic); $y += 104
    }
    $rows = @(
        @("FieldBuilt", 18, $true, $BrandTeal),
        @("فيلد بِلت", 12, $true, $BrandTeal),
        @("Field-tested. Research-backed.", 10, $false, $BrandGray),
        @("من البحث إلى الميدان", 10, $false, $BrandGray),
        @("USB Doctor $AppVersion · by Ahmed Hassan", 10, $false, [System.Drawing.Color]::Black)
    )
    foreach ($r in $rows) {
        $style = if ($r[2]) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
        $lbl = New-Object System.Windows.Forms.Label
        $lbl.Text = $r[0]; $lbl.Font = New-Object System.Drawing.Font("Segoe UI", $r[1], $style); $lbl.ForeColor = $r[3]
        $lbl.TextAlign = "MiddleCenter"; $lbl.Size = New-Object System.Drawing.Size(344, ([int]$lbl.Font.GetHeight() + 8))
        $lbl.Location = New-Object System.Drawing.Point(10, $y); $about.Controls.Add($lbl); $y += $lbl.Height + 2
    }
    $y += 4
    foreach ($c in @(@($ContactEmail, ("mailto:" + $ContactEmail)), @("github.com/ahassan22", $ProfileUrl), @("linkedin.com/in/ahmedhassan30", $LinkedInUrl))) {
        $link = New-Object System.Windows.Forms.LinkLabel
        $link.Text = $c[0]; $link.Tag = $c[1]; $link.TextAlign = "MiddleCenter"; $link.LinkColor = $BrandTeal
        $link.Size = New-Object System.Drawing.Size(344, 24); $link.Location = New-Object System.Drawing.Point(10, $y)
        $link.Add_LinkClicked({ param($s, $e) try { Start-Process $s.Tag } catch { } }); $about.Controls.Add($link)
        $y += 26
    }
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = S 'close'; $ok.Size = New-Object System.Drawing.Size(100, 32); $ok.Location = New-Object System.Drawing.Point(132, ($y + 12))
    $ok.Add_Click({ $about.Close() }); $about.Controls.Add($ok); $about.AcceptButton = $ok
    # size the window to its content, so nothing is cut off at the bottom
    $about.ClientSize = New-Object System.Drawing.Size(364, ($y + 12 + 32 + 20))
    [void]$about.ShowDialog($form)
    $about.Dispose()
}

# ---------- split window ----------
function New-DlgForm([string]$title, [int]$w, [int]$h) {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = $title; $dlg.Font = $font
    $dlg.FormBorderStyle = 'FixedDialog'; $dlg.StartPosition = 'CenterParent'; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
    $dlg.ShowInTaskbar = $false; $dlg.BackColor = [System.Drawing.Color]::White
    if ($form.Icon) { $dlg.Icon = $form.Icon }
    $rtl = ($script:lang -eq 'ar')
    $dlg.RightToLeft = $(if ($rtl) { 'Yes' } else { 'No' }); $dlg.RightToLeftLayout = $rtl
    $dlg.ClientSize = New-Object System.Drawing.Size($w, $h)
    return $dlg
}
function New-DlgCtl([string]$type, [int]$x, [int]$y, [int]$w, [int]$h, [string]$text) {
    $c = New-Ctl $type $x $y $w $h
    if ($text) { $c.Text = $text }
    return $c
}
function Get-FsName([string]$fs) { switch ($fs) { 'fat32' { 'FAT32' } 'ntfs' { 'NTFS' } 'exfat' { 'exFAT' } default { $fs } } }

# Size of every part except the last, in GB. Returns the sizes in MB, or $null when cancelled.
function Show-SizesDialog($plan, [double]$TotalMB, [bool]$IsCar, [string]$DataFs) {
    $n = $plan.Count
    $dlg = New-DlgForm (S 'split_sizes_title') 440 (40 * $n + 100)
    $boxes = New-Object System.Collections.ArrayList
    $st = @{ Result = $null }
    $y = 20
    for ($i = 0; $i -lt $n - 1; $i++) {
        $lbl = New-DlgCtl 'Label' 20 ($y + 3) 230 24 ((S 'split_part') -f ($i + 1), $plan[$i].Label)
        $num = New-DlgCtl 'NumericUpDown' 256 $y 96 28 ''
        $num.RightToLeft = 'No'; $num.DecimalPlaces = 1; $num.Increment = [decimal]0.5; $num.Minimum = [decimal]0.1
        $max = $TotalMB / 1024
        if ($plan[$i].Fs -eq 'fat32') { $max = [Math]::Min($max, $script:CarMaxMB / 1024) }
        $num.Maximum = [decimal][Math]::Floor($max * 10) / 10
        $num.Value = [decimal][Math]::Min([double]$num.Maximum, [Math]::Floor($plan[$i].ShowMB / 1024 * 10) / 10)
        $u = New-DlgCtl 'Label' 358 ($y + 3) 60 24 (S 'gb')
        $dlg.Controls.AddRange(@($lbl, $num, $u)); [void]$boxes.Add($num)
        $y += 40
    }
    $rest = New-DlgCtl 'Label' 20 ($y + 3) 400 24 ''
    $dlg.Controls.Add($rest)
    $upd = {
        $sum = 0; foreach ($b in $boxes) { $sum += [Math]::Floor([double]$b.Value * 1024) }
        $left = [Math]::Floor($TotalMB) - 8 - $sum
        $rest.Text = (S 'split_rest') -f $n, $plan[$n - 1].Label, $(if ($left -gt 0) { Format-Size ($left * 1MB) } else { '0' })
        $rest.ForeColor = $(if ($left -lt 100) { $ColBad } else { $BrandGray })
    }
    foreach ($b in $boxes) { $b.Add_ValueChanged($upd) }
    & $upd
    $okB = New-DlgCtl 'Button' 150 ($y + 44) 130 34 (S 'ok')
    $noB = New-DlgCtl 'Button' 290 ($y + 44) 130 34 (S 'cancel'); $noB.DialogResult = 'Cancel'
    $okB.Add_Click({
        $mb = @($boxes | ForEach-Object { [double][Math]::Floor([double]$_.Value * 1024) })
        $err = Test-SplitPlan @(Get-SplitPlan $TotalMB $n $IsCar $DataFs $mb) $TotalMB
        if ($err) { [void](Show-Msg (S $err) (S 'split_sizes_title') 'OK' 'Warning' $dlg); return }
        $st.Result = $mb; $dlg.DialogResult = 'OK'; $dlg.Close()
    })
    $dlg.Controls.AddRange(@($okB, $noB)); $dlg.CancelButton = $noB
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
    if ($st.Result) { return ,$st.Result }
    return $null
}

# The Split window. Returns the plan (list of parts) or nothing when cancelled.
function Show-SplitDialog($d) {
    $totalMB = [Math]::Floor([double]$d.Size / 1MB)
    $dlg = New-DlgForm (S 'split_title') 500 470
    $st = @{ Custom = $null; Plan = $null; Result = $null }
    $lblD = New-DlgCtl 'Label' 20 14 460 24 (Get-DriveLabel $d)
    $lblD.RightToLeft = 'No'; $lblD.ForeColor = $BrandTeal; $lblD.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
    $lblN = New-DlgCtl 'Label' 20 52 130 24 (S 'split_count')
    $cmbN = New-DlgCtl 'ComboBox' 156 48 60 28 ''
    $cmbN.DropDownStyle = 'DropDownList'; $cmbN.RightToLeft = 'No'; [void]$cmbN.Items.AddRange(@('1', '2', '3', '4'))
    $hint = New-DlgCtl 'Label' 226 52 254 24 (S 'split_one_hint'); $hint.ForeColor = $BrandGray
    $chkCar = New-DlgCtl 'CheckBox' 20 86 460 26 (S 'split_car')
    $lblFs = New-DlgCtl 'Label' 20 120 460 24 (S 'split_fs')
    $rbN = New-DlgCtl 'RadioButton' 36 144 444 24 (S 'split_ntfs'); $rbN.Checked = $true
    $rbE = New-DlgCtl 'RadioButton' 36 170 444 24 (S 'split_exfat')
    $chkCustom = New-DlgCtl 'CheckBox' 20 202 460 26 (S 'split_custom')
    $lv = New-DlgCtl 'ListView' 20 236 460 122 ''
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HeaderStyle = 'Nonclickable'; $lv.RightToLeftLayout = ($script:lang -eq 'ar')
    [void]$lv.Columns.Add((S 'col_part'), 60); [void]$lv.Columns.Add((S 'col_name'), 150)
    [void]$lv.Columns.Add((S 'col_type'), 90); [void]$lv.Columns.Add((S 'col_size'), 136)
    $note = New-DlgCtl 'Label' 20 366 460 40 (S 'split_note'); $note.ForeColor = $BrandGray
    $go = New-DlgCtl 'Button' 190 414 140 36 (S 'split_go')
    $go.BackColor = $BrandAmber; $go.ForeColor = [System.Drawing.Color]::White; $go.FlatStyle = 'Flat'
    $go.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
    $no = New-DlgCtl 'Button' 340 414 140 36 (S 'cancel'); $no.DialogResult = 'Cancel'
    $dlg.Controls.AddRange(@($lblD, $lblN, $cmbN, $hint, $chkCar, $lblFs, $rbN, $rbE, $chkCustom, $lv, $note, $go, $no))
    $dlg.CancelButton = $no

    $refresh = {
        $n = $cmbN.SelectedIndex + 1
        # one FAT32 car part on a large flash would leave most of it unused
        $carOk = -not ($n -eq 1 -and $totalMB -gt ($script:CarMaxMB + 1024))
        $chkCar.Enabled = $carOk; if (-not $carOk -and $chkCar.Checked) { $chkCar.Checked = $false }
        $chkCustom.Enabled = ($n -gt 1); if ($n -eq 1 -and $chkCustom.Checked) { $chkCustom.Checked = $false }
        $fs = $(if ($rbE.Checked) { 'exfat' } else { 'ntfs' })
        $custom = $(if ($chkCustom.Checked) { $st.Custom } else { $null })
        $plan = @(Get-SplitPlan $totalMB $n $chkCar.Checked $fs $custom)
        $st.Plan = $plan
        $lv.BeginUpdate(); $lv.Items.Clear()
        for ($i = 0; $i -lt $plan.Count; $i++) {
            $it = New-Object System.Windows.Forms.ListViewItem([string]($i + 1))
            [void]$it.SubItems.Add([string]$plan[$i].Label); [void]$it.SubItems.Add((Get-FsName $plan[$i].Fs))
            [void]$it.SubItems.Add((Format-Size ([double]$plan[$i].ShowMB * 1MB)))
            [void]$lv.Items.Add($it)
        }
        $lv.EndUpdate()
    }
    $resetCustom = { $st.Custom = $null; if ($chkCustom.Checked) { $chkCustom.Checked = $false } else { & $refresh } }
    $cmbN.Add_SelectedIndexChanged($resetCustom)
    $chkCar.Add_CheckedChanged($resetCustom)
    $rbN.Add_CheckedChanged({ & $refresh })
    $chkCustom.Add_CheckedChanged({
        if ($chkCustom.Checked) {
            $n = $cmbN.SelectedIndex + 1
            $fs = $(if ($rbE.Checked) { 'exfat' } else { 'ntfs' })
            $base = @(Get-SplitPlan $totalMB $n $chkCar.Checked $fs $null)
            $mb = Show-SizesDialog $base $totalMB $chkCar.Checked $fs
            if ($mb) { $st.Custom = @($mb) } else { $st.Custom = $null; $chkCustom.Checked = $false; return }
        } else { $st.Custom = $null }
        & $refresh
    })
    $go.Add_Click({
        $err = Test-SplitPlan $st.Plan $totalMB
        if ($err) { [void](Show-Msg (S $err) (S 'split_title') 'OK' 'Warning' $dlg); return }
        $st.Result = $st.Plan; $dlg.DialogResult = 'OK'; $dlg.Close()
    })
    $chkCar.Checked = $rbCar.Checked          # follow the main window's choice
    $cmbN.SelectedIndex = 1                   # 2 parts to start with
    & $refresh
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
    if ($st.Result) { return ,$st.Result }
}

# ---------- events ----------
$btnEn.Add_Click({ Set-Language 'en'; Save-Settings })
$btnAr.Add_Click({ Set-Language 'ar'; Save-Settings })
$btnRefresh.Add_Click({ Update-Drives })
$cmbDrive.Add_SelectedIndexChanged({ Update-BackupButton })
$rbPc.Add_CheckedChanged({ Save-Settings }); $rbCar.Add_CheckedChanged({ Save-Settings })
$btnAbout.Add_Click({ Show-About })
$btnCopy.Add_Click({ try { [System.Windows.Forms.Clipboard]::SetText((Get-ReportText)) } catch { } })
$btnStop.Add_Click({
    $script:stopping = $true; $script:sync.Cancel = $true; $btnStop.Enabled = $false
    Write-FBLog 'stop pressed'
})
$btnCheck.Add_Click({
    if (-not (Start-Run 'check and fix')) { return }
    Start-Phase 'check' { Invoke-CheckAndRepair $Number $UniqueId $Mode $Sync } @{
        Number = $script:target.Number; UniqueId = $script:target.UniqueId; Mode = (Get-ModeKey) }
})
$btnSplit.Add_Click({
    $d = Get-SelectedDrive
    if (-not $d) { return }
    $plan = Show-SplitDialog $d               # not wrapped in @(): that would nest the list one level deeper
    if (-not $plan) { return }
    $plan = @($plan)
    foreach ($p in $plan) { if (-not ($p -is [hashtable]) -or -not $p.Label -or -not $p.Fs) { Write-FBLog 'split: invalid plan, nothing done'; return } }
    $lines = @()
    for ($i = 0; $i -lt $plan.Count; $i++) { $lines += ('{0}) {1} - {2} - {3}' -f ($i + 1), $plan[$i].Label, (Get-FsName $plan[$i].Fs), (Format-Size ([double]$plan[$i].ShowMB * 1MB))) }
    $msg = (S 'split_confirm') -f $d.Model, (Format-Size $d.Size), $plan.Count, ($lines -join "`n")
    if (-not (Ask-Format $msg (S 'split_title'))) { return }
    if (-not (Start-Run 'split')) { return }
    Write-FBLog ('split plan: ' + ($lines -join ' ; '))
    Add-Findings (New-Finding 'info_drive' 'info' @($d.Model, (Format-Size $d.Size)))
    $clean = @($plan | ForEach-Object { @{ SizeMB = [double]$_.SizeMB; Fs = [string]$_.Fs; Label = [string]$_.Label } })
    Start-Phase 'rebuild' { Invoke-Rebuild $Number $UniqueId $Mode $Sync $Plan } @{
        Number = $script:target.Number; UniqueId = $script:target.UniqueId; Mode = 'split'; Plan = $clean }
})
$btnBackup.Add_Click({
    $d = Get-SelectedDrive
    if (-not (Test-Readable $d)) { return }
    $used = [double]0
    foreach ($tok in ([string]$d.Letters -split '\s+')) {
        if (-not $tok) { continue }
        try { $v = Get-Volume -DriveLetter ($tok.TrimEnd(':')) -ErrorAction Stop; $used += ([double]$v.Size - [double]$v.SizeRemaining) } catch { }
    }
    if ((Show-Msg ((S 'copy_ask') -f (Format-Size $used)) (S 'copy_title') 'YesNo' 'Question') -ne 'Yes') { return }
    $safe = ($d.Model -replace '[^A-Za-z0-9\-]+', '_').Trim('_'); if (-not $safe) { $safe = 'FlashDrive' }
    if ($safe.Length -gt 40) { $safe = $safe.Substring(0, 40) }
    $dest = Join-Path ([Environment]::GetFolderPath('MyDocuments')) (Join-Path $BackupFolder ($safe + '_' + (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss')))
    if (-not (Start-Run 'copy files')) { return }
    Start-Phase 'copy' { Copy-DriveFiles $Number $UniqueId $Dest $Sync } @{
        Number = $script:target.Number; UniqueId = $script:target.UniqueId; Dest = $dest }
})

# notice flash drives being plugged in or pulled out
$watch = New-Object System.Windows.Forms.Timer
$watch.Interval = 2500
$watch.Add_Tick({
    if ($script:busy) { return }
    $sig = Get-UsbSignature
    if ($sig -ne $script:signature) { $script:signature = $sig; Update-Drives }
})
$form.Add_FormClosing({
    param($sender, $e)
    if ($script:busy) {
        $step = [string]$script:sync.Step
        $q = $(if ($NoStopSteps -contains $step) { S 'close_format' } else { S 'close_busy' })
        if ((Show-Msg $q 'USB Doctor' 'YesNo' 'Warning') -ne 'Yes') { $e.Cancel = $true; return }
        $script:sync.Cancel = $true
        Write-FBLog ('window closed while busy, step ' + $step)
        if ($step -eq 'st_errors') { Get-Process -Name chkdsk -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue }
    }
    Save-Settings
})

# ---------- start ----------
if ($settings.mode -eq 'car') { $rbCar.Checked = $true } else { $rbPc.Checked = $true }
$script:signature = Get-UsbSignature
Update-Drives -PreferNewest
Set-Language $script:lang
$watch.Start()
[System.Windows.Forms.Application]::Run($form)
$watch.Stop()
# end the process even if background work is still finishing, so closing always closes
[Environment]::Exit(0)
