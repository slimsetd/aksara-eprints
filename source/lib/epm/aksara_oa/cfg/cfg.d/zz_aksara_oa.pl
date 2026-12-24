# SPDX-License-Identifier: LGPL-3.0-only
# AKSARA: enable only for this archive via EPM.
$c->{aksara_enabled} = 1;
$c->{plugins}->{"Screen::Aksara"}->{params}->{disable} = 0;
$c->{aksara_max_records} = 20000;
$c->{aksara_max_documents} = 100000;
$c->{aksara_max_files} = 100000;
