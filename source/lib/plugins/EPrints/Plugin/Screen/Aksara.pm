# SPDX-License-Identifier: LGPL-3.0-only
# Copyright 2026 Difoss Development Team.
package EPrints::Plugin::Screen::Aksara;
use strict;
use warnings;
use EPrints::Plugin::Screen;
use POSIX qw(strftime);
use Cwd qw(abs_path);
use Errno qw(ENOENT EACCES EPERM ENOTDIR);
use Fcntl qw(:mode);
our @ISA = qw(EPrints::Plugin::Screen);

my @STATUS = qw(public embargo restricted metadata review);
my %LABEL = (
  public => 'Public — local files ready',
  embargo => 'Active embargo',
  restricted => 'Restricted access',
  metadata => 'Metadata only',
  review => 'Review required',
);
my @FLAGS = qw(mixed_access missing_license missing_main unknown_security invalid_embargo
               embargo_conflict expired_embargo volatile_only storage_not_ready);
my %FLAG_LABEL = (
  mixed_access => 'Public alongside non-public documents',
  missing_license => 'Public file without recorded licence',
  missing_main => 'Main file absent, empty or unverified',
  unknown_security => 'Missing or unknown security value',
  invalid_embargo => 'Invalid or incomplete embargo date',
  embargo_conflict => 'Public security with embargo date',
  expired_embargo => 'Past embargo date still present',
  volatile_only => 'Only derived/volatile documents',
  storage_not_ready => 'One or more registered files have unverified or failed storage checks',
);

sub new {
  my ($class, %params) = @_;
  my $self = $class->SUPER::new(%params);
  $self->{appears} = [{place => "admin_actions_editorial", position => 1450}];
  return $self;
}

sub can_be_viewed {
  my ($self) = @_;
  my $repo = $self->{repository};
  return 0 unless $repo && $repo->config("aksara_enabled");
  my $user = $repo->current_user;
  return 0 unless $user;
  return ($user->get_value("usertype") || "") eq "admin" ? 1 : 0;
}

sub _today { strftime("%Y-%m-%d", gmtime()) }
sub _str { defined $_[0] && !ref($_[0]) ? "$_[0]" : "" }
sub _valid_date {
  my ($s) = @_;
  return 0 unless $s =~ /\A(\d{4})-(\d{2})-(\d{2})\z/;
  my ($y,$m,$d) = ($1+0,$2+0,$3+0);
  return 0 if !$y || $m < 1 || $m > 12 || $d < 1;
  my @days=(31,28,31,30,31,30,31,31,30,31,30,31);
  $days[1]=29 if $y%4==0 && ($y%100!=0 || $y%400==0);
  return $d <= $days[$m-1];
}

# Document readiness requires both metadata and registered local-file checks.
sub classify_document {
  my ($d,$today) = @_;
  my %flags;
  my $security = _str($d->{security});
  my $embargo = _str($d->{embargo});
  my $licence = _str($d->{license});
  $licence =~ s/^\s+|\s+$//g;
  my $known = $security eq "public" || $security eq "validuser" || $security eq "staffonly";
  $flags{unknown_security}=1 unless $known;
  $flags{missing_main}=1 unless $d->{main_ok};
  $flags{storage_not_ready}=1 unless $d->{storage_ok};
  $flags{invalid_embargo}=1 if length($embargo) && !_valid_date($embargo);
  $flags{embargo_conflict}=1 if length($embargo) && $security eq "public";
  $flags{expired_embargo}=1 if length($embargo) && _valid_date($embargo) && $embargo lt $today;
  my $status;
  if (!$known || !$d->{main_ok} || !$d->{storage_ok} || $flags{invalid_embargo} || $flags{expired_embargo}) {
    $status = "review";
  } elsif (length $embargo) {
    # Conservative: embargo date equal to today is treated as active.
    $status = "embargo";
  } elsif ($security eq "public") {
    $status = "public";
    $flags{missing_license}=1 if $licence eq "" || $licence =~ /\A(?:unknown|unspecified|none)\z/i;
  } else {
    $status = "restricted";
  }
  return {status=>$status, flags=>\%flags, license=>$licence};
}

# Deposit = one exclusive category; public wins only with an eligible main file.
sub finalize_record {
  my ($r) = @_;
  my $n = $r->{counts};
  if ($n->{public}) {
    $r->{status}="public";
    $r->{flags}{mixed_access}=1 if $n->{embargo} || $n->{restricted} || $n->{review};
  } elsif ($n->{review}) {
    $r->{status}="review";
  } elsif ($n->{embargo}) {
    $r->{status}="embargo";
  } elsif ($n->{restricted}) {
    $r->{status}="restricted";
  } else {
    $r->{status}="metadata";
    $r->{flags}{volatile_only}=1 if $r->{volatile};
  }
  return $r;
}

sub _limit {
  my ($repo,$key,$default,$ceiling)=@_;
  my $v=$repo->config($key);
  return $default unless defined $v && $v =~ /\A[1-9][0-9]{0,6}\z/ && $v <= $ceiling;
  return 0+$v;
}

# Internal service: invoked only through authenticated screen or local CLI test.
# No commit(), SQL writes, file content reads or remote retrieval. Scan each dataset once.
# EPrints 3.4.7 Document::local_path is documents_path / eprint.dir / %02d(pos).
# Storage::Local retrieves the generic file-ID.bin first, then its recorded
# sourceid filename. Never derive paths from a URL or guess the disk number.
my @FILE_STATUS=qw(ready missing unreadable empty size_mismatch size_unknown not_regular unsafe_path
                   unregistered remote_unverified storage_unverified);
my %FILE_LABEL=(
 ready=>"Present, readable, size matches", missing=>"Missing on disk",
 unreadable=>"Not readable by report process", empty=>"Empty file",
 size_mismatch=>"Size differs from metadata", size_unknown=>"Expected size unavailable",
 not_regular=>"Not a regular file", unsafe_path=>"Unsafe storage path / symlink",
 unregistered=>"No registered local copy", remote_unverified=>"Remote storage not verified",
 storage_unverified=>"Storage not verified",
);

sub _safe_relative {
  my ($value)=@_;
  return 0 unless defined($value) && length($value) && $value !~ m{\A/|[\x00-\x1f\x7f\\]};
  for my $part (split m{/},$value,-1) { return 0 if $part eq '' || $part eq '.' || $part eq '..'; }
  return 1;
}

sub _storage_root {
  my ($repo)=@_;
  my $configured=_str($repo->config("documents_path"));
  my $archive=_str($repo->config("archiveroot"));
  my $resolved;
  if ($configured =~ m{\A/} && -d $configured && -r $configured && -x $configured) {
    $resolved=abs_path($configured);
    $resolved=undef if defined($resolved) && $resolved eq "/";
  }
  my $plugin=eval {$repo->plugin("Storage::Local")};
  my $local_enabled=defined($plugin) && eval {$plugin->isa("EPrints::Plugin::Storage::Local")} ? 1 : 0;
  return {archive=>$archive,configured=>$configured,root=>$resolved,local_enabled=>$local_enabled};
}

# Check from the configured, canonical documents root; never follow symlink
# components underneath it, including a symlink to a file outside the archive.
# lstat and permission checks only: no hashing, reading, modifying or moving files.
sub check_local_path {
  my ($storage,$relative,$expected)=@_;
  return {state=>"unsafe_path"} unless _safe_relative($relative);
  my $base=$storage->{root};
  my $display=defined($base)?$base:$storage->{configured};
  my $path=length($display||"") ? "$display/$relative" : "";
  return {state=>"storage_unverified",path=>$path} unless defined $base;
  my $current=$base;
  my @parts=split m{/},$relative;
  for my $n (0..$#parts) {
    $current.="/".$parts[$n];
    my @st=lstat($current);
    if (!@st) {
      my $state=$! == ENOENT ? "missing" : ($! == EACCES || $! == EPERM ? "unreadable" :
                 ($! == ENOTDIR ? "not_regular" : "storage_unverified"));
      return {state=>$state,path=>$path};
    }
    return {state=>"unsafe_path",path=>$path} if S_ISLNK($st[2]);
    if ($n<$#parts) {
      return {state=>"not_regular",path=>$path} unless S_ISDIR($st[2]);
      return {state=>"unreadable",path=>$path} unless -x $current;
      next;
    }
    return {state=>"not_regular",path=>$path} unless S_ISREG($st[2]);
    my $size=$st[7];
    my $state=!-r $current ? "unreadable" : !$size ? "empty" :
      (!defined($expected) || $expected !~ /\A[0-9]+\z/) ? "size_unknown" :
      $size!=$expected ? "size_mismatch" : "ready";
    return {state=>$state,path=>$path,actual=>$size};
  }
  return {state=>"storage_unverified",path=>$path};
}

# A local copy must be registered in EPrints, not merely found on disk.
# sourceid is the actual local retrieval filename; generic ID.bin is EPrints'
# first-choice fallback even for named-file configurations.
sub audit_file {
  my ($storage,$folder,$file)=@_;
  my $name=_str($file->get_value("filename"));
  my $id=_str($file->id);
  my $expected=_str($file->get_value("filesize"));
  my $copies=$file->get_value("copies");
  my @copies=ref($copies) eq "ARRAY" ? grep {ref($_) eq "HASH"} @$copies : ();
  my @local=grep {($_->{pluginid}||"") eq "Storage::Local"} @copies;
  my $remote=scalar grep {($_->{pluginid}||"") ne "Storage::Local"} @copies;
  my $base={fileid=>$id,name=>$name,expected=>$expected,remote_copies=>$remote};
  return {%$base,state=>"unsafe_path"} unless defined $folder && _safe_relative($folder) && $id =~ /\A[0-9]+\z/;
  my $generic="$folder/$id.bin";
  if (!@local) {
    # Show expected directory only; do not assert a path for an unregistered
    # or remote copy. Never invoke remote storage or scan unregistered files.
    my $root=$storage->{root}||$storage->{configured}||"";
    return {%$base,state=>@copies?"remote_unverified":"unregistered",
      path=>length($root)?"$root/$folder/":""};
  }
  return {%$base,state=>"storage_unverified",path=>($storage->{root}||$storage->{configured}||"")."/$generic"}
    unless $storage->{local_enabled};
  my $g=check_local_path($storage,$generic,$expected);
  # Local open_read tries generic first. If a present generic is invalid,
  # report that rather than hiding it behind a healthy named candidate.
  if ($g->{state} ne "missing" && $g->{state} ne "unreadable") {
    return {%$base,%$g};
  }
  my $best;
  for my $copy (@local) {
    my $source=_str($copy->{sourceid});
    next unless _safe_relative($source);
    my $candidate=check_local_path($storage,"$folder/$source",$expected);
    $candidate->{alternative}=$g->{path} || "";
    return {%$base,%$candidate} if $candidate->{state} eq "ready";
    $best=$candidate if !defined($best) || ($best->{state} eq "missing" && $candidate->{state} ne "missing");
  }
  return {%$base,%$g} if $g->{state} eq "unreadable";
  return {%$base,%$best} if $best;
  # No safe sourceid; generic path checked but cannot safely inspect named path.
  return {%$base,state=>"unsafe_path",path=>$g->{path}};
}

sub collect_report {
  my ($repo,$today) = @_;
  $today ||= _today();
  my $archive=$repo->dataset("archive")->search;
  my $documents=$repo->dataset("document")->search;
  my $total=$archive->count;
  my $doc_total=$documents->count;
  my $max=_limit($repo,"aksara_max_records",20000,100000);
  my $max_docs=_limit($repo,"aksara_max_documents",100000,500000);
  return {error=>"Report not calculated: archive or document count exceeds the configured scan limit ($max records / $max_docs documents). No partial statistics shown."}
      if $total > $max || $doc_total > $max_docs;
  my $storage=_storage_root($repo);
  my $max_files=_limit($repo,"aksara_max_files",100000,500000);
  my @audit;
  my %file_status=map {$_=>0} @FILE_STATUS;
  my $file_limit_hit=0;
  my %rows;
  $archive->map(sub {
    my (undef,undef,$item)=@_;
    my $id=$item->id;
    my $date=_str($item->get_value("date"));
    my ($year)=$date =~ /\A(\d{4})(?:-|\z)/;
    $year="Unknown" if !defined $year || $year eq "0000";
    my $type=_str($item->get_value("type")) || "Unknown";
    $rows{$id}={id=>$id, title=>_str($item->get_value("title")),
      year=>$year, type=>$type, counts=>{public=>0,embargo=>0,restricted=>0,review=>0},
      flags=>{}, licenses=>{}, volatile=>0, primary=>0, public_licensed=>0,
      dir=>_str($item->get_value("dir")),files_ready=>0,files_checked=>0,configured_public=>0};
  });
  $documents->map(sub {
    my (undef,undef,$doc)=@_;
    my $parent=$doc->get_value("eprintid");
    return unless defined $parent;
    my $r=$rows{$parent};
    return unless $r;
    if ($doc->has_relation(undef,"isVolatileVersionOf")) { $r->{volatile}++; return; }
    return if $file_limit_hit;
    $r->{primary}++;
    my $main=$doc->get_main;
    my $objects=$doc->get_value("files");
    my @files=ref($objects) eq "ARRAY" ? @$objects : ();
    if (@audit+@files>$max_files) { $file_limit_hit=1; return; }
    my $pos=_str($doc->get_value("pos"));
    my $folder=_safe_relative($r->{dir}) && $pos =~ /\A[0-9]{1,8}\z/ ?
       $r->{dir}."/".sprintf("%02d",$pos) : undef;
    my $main_ok=0;
    my $storage_ok=@files?1:0;
    my @document_audit;
    my $security=_str($doc->get_value("security"));
    my $embargo=_str($doc->get_value("date_embargo"));
    $r->{configured_public}++ if $security eq "public" && $embargo eq "";
    for my $file (@files) {
      my $f=audit_file($storage,$folder,$file);
      my $is_main=defined($main) && length($main) && $f->{name} eq $main;
      $main_ok=1 if $is_main && $f->{expected}=~/\A[0-9]+\z/ && $f->{expected}>0;
      $storage_ok=0 unless $f->{state} eq "ready";
      $r->{files_ready}++ if $f->{state} eq "ready";
      $r->{files_checked}++;
      $file_status{$f->{state}}++;
      push @document_audit,{%$f,eprintid=>$parent,docid=>$doc->id,main=>$is_main?1:0,
        security=>$security,embargo=>$embargo};
    }
    my $v=classify_document({
      security=>$security, embargo=>$embargo,
      license=>$doc->get_value("license"), main_ok=>$main_ok, storage_ok=>$storage_ok},$today);
    $_->{doc_status}=$v->{status} for @document_audit;
    push @audit,@document_audit;
    $r->{counts}{$v->{status}}++;
    $r->{flags}{$_}=1 for keys %{$v->{flags}};
    if ($v->{status} eq "public" && !$v->{flags}{missing_license}) {
      $r->{licenses}{$v->{license}}++;
      $r->{public_licensed}++;
    }
  });
  return {error=>"Report not calculated: file audit exceeds the configured limit ($max_files files). No partial statistics shown."} if $file_limit_hit;
  my %n=map {$_=>0} @STATUS;
  my (%years,%types,%licenses,%flags);
  my ($public_docs,$licensed_docs,$public_licensed,$volatile,$primary,$configured_public,$configured_deposits)=(0,0,0,0,0,0,0);
  my @rows=map { finalize_record($rows{$_}) } sort {$b<=>$a} keys %rows;
  for my $r (@rows) {
    my $status=$r->{status};
    $n{$status}++;
    $years{$r->{year}}{total}++;
    $years{$r->{year}}{$status}++;
    $types{$r->{type}}{total}++;
    $types{$r->{type}}{$status}++;
    $flags{$_}++ for keys %{$r->{flags}};
    $licenses{$_}+=$r->{licenses}{$_} for keys %{$r->{licenses}};
    $public_docs+=$r->{counts}{public};
    $licensed_docs+=$r->{public_licensed};
    $public_licensed++ if $r->{public_licensed};
    $volatile+=$r->{volatile};
    $primary+=$r->{primary};
    $configured_public+=$r->{configured_public};
    $configured_deposits++ if $r->{configured_public};
  }
  return {error=>"Archive changed during report generation. Refresh and try again."}
    if scalar(@rows)!=$total;
  return {rows=>\@rows, total=>$total, status=>\%n, years=>\%years, types=>\%types,
    flags=>\%flags, licenses=>\%licenses, public_docs=>$public_docs,
    licensed_docs=>$licensed_docs, public_licensed=>$public_licensed, primary=>$primary,
    volatile=>$volatile, today=>$today, configured_public=>$configured_public,
    configured_deposits=>$configured_deposits, readiness_gap=>$configured_deposits-$n{public}, storage=>$storage,
    audit=>\@audit, file_status=>\%file_status,
    inbox=>$repo->dataset("inbox")->search->count, buffer=>$repo->dataset("buffer")->search->count};
}

sub _report {
  my ($self)=@_;
  return $self->{aksara_report} if exists $self->{aksara_report};
  my $report=eval { collect_report($self->{repository}) };
  if (!$report) {
    $self->{repository}->log("AKSARA: report read failed; details withheld from browser");
    $report={error=>"Report unavailable. Check the repository error log."};
  }
  return $self->{aksara_report}=$report;
}
sub _filter {
  my ($self)=@_;
  my $f=$self->{repository}->param("aksara_status") || "all";
  return exists $LABEL{$f} ? $f : "all";
}
sub _filtered {
  my ($report,$filter)=@_;
  return grep {$filter eq "all" || $_->{status} eq $filter} @{$report->{rows}};
}
sub _file_filter {
  my ($self)=@_;
  my $f=$self->{repository}->param("aksara_files")||"all";
  return exists $FILE_LABEL{$f} ? $f : "all";
}
sub _filtered_files {
  my ($report,$filter,$file_filter)=@_;
  my %allowed=map {$_->{id}=>1} _filtered($report,$filter);
  return grep {$allowed{$_->{eprintid}} && ($file_filter eq "all" || $_->{state} eq $file_filter)} @{$report->{audit}};
}
sub _url {
  my ($self,%query)=@_;
  my $url=$self->{repository}->config("rel_cgipath")."/users/home?screen=Aksara";
  # All query values come from fixed status/format tokens or validated page numbers.
  for my $key (sort keys %query) {
    my $value = $query{$key};
    my $valid = defined($value) && !ref($value) &&
      ( ($key eq "aksara_status" && ($value eq "all" || exists $LABEL{$value}))
      || ($key eq "aksara_files" && ($value eq "all" || exists $FILE_LABEL{$value}))
      || ($key eq "aksara_format" && ($value eq "csv" || $value eq "storagecsv"))
      || (($key eq "aksara_page" || $key eq "aksara_filepage") && $value =~ /\A[1-9][0-9]{0,5}\z/) );
    die "Invalid report URL parameter" unless $valid;
    $url.="&$key=$query{$key}";
  }
  return $url;
}

# All values are DOM text nodes, not interpolated markup.
sub _el {
  my ($repo,$parent,$tag,$text,%attrs)=@_;
  my $node=$repo->make_element($tag,%attrs);
  $node->appendChild($repo->make_text("$text")) if defined $text;
  $parent->appendChild($node);
  return $node;
}
sub _table {
  my ($repo,$parent,$heads,$rows)=@_;
  my $scroll=_el($repo,$parent,"div",undef,class=>"aksara-scroll");
  my $table=_el($repo,$scroll,"table",undef,class=>"aksara-table");
  my $th=_el($repo,_el($repo,$table,"thead",undef),"tr",undef);
  _el($repo,$th,"th",$_,scope=>"col") for @$heads;
  my $body=_el($repo,$table,"tbody",undef);
  for my $row (@$rows) {
    my $tr=_el($repo,$body,"tr",undef);
    _el($repo,$tr,"td",defined($_)?$_:"") for @$row;
  }
  return $table;
}
sub _pct { $_[1] ? sprintf("%.2f%%",100*$_[0]/$_[1]) : "N/A" }

sub render {
  my ($self)=@_;
  my $repo=$self->{repository};
  my $frag=$repo->make_doc_fragment;
  return $frag unless $self->can_be_viewed;
  my $r=$self->_report;
  my $wrap=_el($repo,$frag,"div",undef,class=>"aksara");
  _el($repo,$wrap,"p","REPOSITORY ACCESS AUDIT",class=>"aksara-kicker");
  _el($repo,$wrap,"h2","AKSARA | Open Access Readiness & Repository Audit");
  _el($repo,$wrap,"p","Read-only audit of published deposits. Public — local files ready means configured public access plus verified local file presence, read permission and matching recorded size. It does not prove anonymous web access or legal reuse rights.");
  if ($r->{error}) { _el($repo,$wrap,"p",$r->{error},class=>"aksara-warning"); return $frag; }
  _el($repo,$wrap,"p","As of $r->{today} (UTC) | Archive: $r->{total} | Inbox: $r->{inbox} | Review buffer: $r->{buffer}",class=>"aksara-meta");
  _el($repo,$wrap,"h3","Active repository storage");
  _table($repo,$wrap,["Location","Path"],[
    ["Archive root", $r->{storage}{archive}||"Not configured"],
    ["Configured documents_path",$r->{storage}{configured}||"Not configured"],
    ["Resolved local storage root",$r->{storage}{root}||"Unavailable — local files cannot be verified"],
    ["EPrints local storage plugin",$r->{storage}{local_enabled}?"Enabled":"Not verified — local readiness unavailable"],
  ]);
  _el($repo,$wrap,"p","File paths below are server-side paths, not public URLs. Only registered non-volatile archive files are audited; remote copies are never fetched.");
  my $cards=_el($repo,$wrap,"div",undef,class=>"aksara-cards");
  for my $s (@STATUS) {
    my $card=_el($repo,$cards,"a",undef,class=>"aksara-card aksara-$s",href=>$self->_url(aksara_status=>$s));
    _el($repo,$card,"span",$LABEL{$s});
    _el($repo,$card,"strong",$r->{status}{$s});
    _el($repo,$card,"small",_pct($r->{status}{$s},$r->{total})." of archive");
  }
  _el($repo,$wrap,"h3","Open Access readiness gap");
  _el($repo,$wrap,"p","Both rates use all archived deposits as denominator. A configured-public deposit has at least one primary document set to public with no recorded embargo. Locally ready deposits also pass the file audit.");
  _table($repo,$wrap,["Deposit-level metric","Deposits","Share of archive"],[
    ["Configured public",$r->{configured_deposits},_pct($r->{configured_deposits},$r->{total})],
    ["Verified local readiness",$r->{status}{public},_pct($r->{status}{public},$r->{total})],
    ["Readiness gap",$r->{readiness_gap},$r->{total}?sprintf("%.2f percentage points",100*$r->{readiness_gap}/$r->{total}):"N/A"],
  ]);
  _el($repo,$wrap,"h3","Access and licence coverage");
  my $bar=_el($repo,$wrap,"div",undef,class=>"aksara-bar",role=>"img",
    "aria-label"=>join("; ",map {"$LABEL{$_}: $r->{status}{$_}"} @STATUS));
  for my $s (@STATUS) {
    next unless $r->{status}{$s};
    my $w=_pct($r->{status}{$s},$r->{total});
    # More precise widths preserve small non-zero segments.
    $w=sprintf("%.6f%%",100*$r->{status}{$s}/$r->{total});
    _el($repo,$bar,"span",undef,class=>"aksara-seg aksara-$s",style=>"width:$w",title=>"$LABEL{$s}: $r->{status}{$s}");
  }
  _table($repo,$wrap,["Metric","Count"],[
    ["Primary/non-volatile documents in archive",$r->{primary}],
    ["Derived/volatile documents excluded",$r->{volatile}],
    ["Documents configured public (no recorded embargo)",$r->{configured_public}],
    ["Public documents with verified local files",$r->{public_docs}],
    ["Public documents with recorded licence",$r->{licensed_docs}],
    ["Public documents without recorded licence",$r->{public_docs}-$r->{licensed_docs}],
    ["Deposits with at least one licensed public document",$r->{public_licensed}],
  ]);
  my $groups=_el($repo,$wrap,"div",undef,class=>"aksara-groups");
  for my $pair (["Publication year",$r->{years}],["Deposit type",$r->{types}]) {
    my ($label,$group)=@$pair;
    my $section=_el($repo,$groups,"section",undef);
    _el($repo,$section,"h3",$label);
    my @keys=$label eq "Publication year" ? reverse sort keys %$group : sort keys %$group;
    _table($repo,$section,[$label,"Total","Public","Embargo","Restricted","Metadata","Review"],[
      map {my $k=$_; [$k,$group->{$k}{total},map {$group->{$k}{$_}||0} @STATUS]} @keys
    ]);
  }
  _el($repo,$wrap,"h3","Physical file audit");
  _table($repo,$wrap,["File status","Registered files"],[map {[$FILE_LABEL{$_},$r->{file_status}{$_}||0]} @FILE_STATUS]);
  _el($repo,$wrap,"p","A missing file, size mismatch, unsafe path or remote-only copy prevents that document from being classified as locally ready. One healthy public document can still make its deposit public; inspect mixed-access and storage flags.");
  _el($repo,$wrap,"h3","Recorded licences on public documents");
  _table($repo,$wrap,["Licence code","Documents"],[map {[$_,$r->{licenses}{$_}]} sort keys %{$r->{licenses}}]);
  _el($repo,$wrap,"h3","Quality review indicators");
  _el($repo,$wrap,"p","Flags count affected deposits and may overlap; they are not added to the five exclusive access categories.");
  _table($repo,$wrap,["Indicator","Deposits"],[map {[$FLAG_LABEL{$_},$r->{flags}{$_}||0]} @FLAGS]);
  my $filter=$self->_filter;
  my @rows=_filtered($r,$filter);
  my $nav=_el($repo,$wrap,"div",undef,class=>"aksara-nav");
  _el($repo,$nav,"a","All deposits",href=>$self->_url(),class=>"aksara-link");
  _el($repo,$nav,"a","Download deposit CSV (filtered)",href=>$self->_url(aksara_status=>$filter,aksara_format=>"csv"),class=>"aksara-download");
  my $page=$repo->param("aksara_page") || 1;
  $page=1 unless $page =~ /\A[1-9][0-9]{0,5}\z/;
  my $pages=@rows ? int((@rows+99)/100):1;
  $page=$pages if $page>$pages;
  my $from=($page-1)*100;
  my $to=$from+99; $to=$#rows if $to>$#rows;
  my @view=@rows ? @rows[$from..$to] : ();
  _el($repo,$wrap,"h3","Deposit details: ".($filter eq "all"?"All":$LABEL{$filter}));
  _el($repo,$wrap,"p",scalar(@rows)." matching deposits | Page $page of $pages | 100 per page");
  _table($repo,$wrap,["ID","Title","Year","Type","Access status","Primary docs","Files ready / registered","Flags"],[
    map {[$_->{id},$_->{title},$_->{year},$_->{type},$LABEL{$_->{status}},$_->{primary},"$_->{files_ready} / $_->{files_checked}",
      join("; ",map {$FLAG_LABEL{$_}} sort keys %{$_->{flags}})]} @view
  ]);
  my $pager=_el($repo,$wrap,"div",undef,class=>"aksara-nav");
  _el($repo,$pager,"a","Previous",href=>$self->_url(aksara_status=>$filter,aksara_page=>$page-1)) if $page>1;
  _el($repo,$pager,"a","Next",href=>$self->_url(aksara_status=>$filter,aksara_page=>$page+1)) if $page<$pages;
  my $ff=$self->_file_filter;
  my @file_rows=_filtered_files($r,$filter,$ff);
  my $fp=$repo->param("aksara_filepage")||1;
  $fp=1 unless $fp =~ /\A[1-9][0-9]{0,5}\z/;
  my $fps=@file_rows?int((@file_rows+99)/100):1;
  $fp=$fps if $fp>$fps;
  my $fstart=($fp-1)*100;
  my $fend=$fstart+99; $fend=$#file_rows if $fend>$#file_rows;
  my @fv=@file_rows?@file_rows[$fstart..$fend]:();
  _el($repo,$wrap,"h3","File-level storage details");
  my $fn=_el($repo,$wrap,"div",undef,class=>"aksara-nav");
  _el($repo,$fn,"a","All file statuses",href=>$self->_url(aksara_status=>$filter,aksara_files=>"all"));
  for my $state (@FILE_STATUS) {
    next unless $r->{file_status}{$state};
    _el($repo,$fn,"a",$FILE_LABEL{$state},href=>$self->_url(aksara_status=>$filter,aksara_files=>$state));
  }
  _el($repo,$fn,"a","Download storage audit CSV",class=>"aksara-download",
    href=>$self->_url(aksara_status=>$filter,aksara_files=>$ff,aksara_format=>"storagecsv"));
  _el($repo,$wrap,"p",scalar(@file_rows)." matching files | Page $fp of $fps");
  _table($repo,$wrap,["Deposit / document / file ID","Filename","Role","Security","Document status","Local path / expected directory","Bytes (recorded / actual)","File check"],[
    map {["$_->{eprintid} / $_->{docid} / $_->{fileid}",$_->{name},$_->{main}?"Main":"Supplement",
      $_->{security},$LABEL{$_->{doc_status}},($_->{path}||"Unavailable").($_->{alternative}?" | Generic candidate: $_->{alternative}":""),
      ($_->{expected} eq ""?"Unknown":$_->{expected})." / ".(defined $_->{actual}?$_->{actual}:"—"),$FILE_LABEL{$_->{state}}]} @fv
  ]);
  my $fnav=_el($repo,$wrap,"div",undef,class=>"aksara-nav");
  _el($repo,$fnav,"a","Previous files",href=>$self->_url(aksara_status=>$filter,aksara_files=>$ff,aksara_filepage=>$fp-1)) if $fp>1;
  _el($repo,$fnav,"a","Next files",href=>$self->_url(aksara_status=>$filter,aksara_files=>$ff,aksara_filepage=>$fp+1)) if $fp<$fps;
  _el($repo,$wrap,"p","Developed by the Difoss Development Team | Lead developer: Dwi Fajar Saputra | LGPL-3.0-only",class=>"aksara-meta");
  return $frag;
}

# Neutralize spreadsheet formula cells, quote every field, preserve UTF-8.
sub csv_cell {
  my $s=_str($_[0]);
  $s="'".$s if $s =~ /\A[\s\x00-\x1f]*[=+\-\@]/ || $s =~ /\A[\t\r\n]/;
  $s =~ s/"/""/g;
  return '"'.$s.'"';
}
sub csv_bytes {
  my ($report,$filter)=@_;
  require Encode;
  my @lines;
  push @lines,join(",",map {csv_cell($_)} qw(eprintid title publication_year type access_status primary_documents public_documents embargo_documents restricted_documents review_documents volatile_documents configured_public_documents configured_public_deposit readiness_gap_deposit registered_files local_ready_files public_documents_with_recorded_license public_license_codes review_flags report_date_utc));
  for my $r (_filtered($report,$filter)) {
    push @lines,join(",",map {csv_cell($_)} ($r->{id},$r->{title},$r->{year},$r->{type},$r->{status},$r->{primary},
      map_value_counts($r),$r->{volatile},$r->{configured_public},($r->{configured_public}?1:0),($r->{configured_public} && $r->{status} ne 'public'?1:0),$r->{files_checked},$r->{files_ready},$r->{public_licensed},join(";",sort keys %{$r->{licenses}}),
      join(";",sort keys %{$r->{flags}}),$report->{today}));
  }
  return Encode::encode("UTF-8","\x{FEFF}".join("\r\n",@lines)."\r\n");
}
sub map_value_counts { my ($r)=@_; return map {$r->{counts}{$_}} qw(public embargo restricted review); }

sub storage_csv_bytes {
  my ($report,$filter,$ff)=@_;
  require Encode;
  my @lines;
  push @lines,join(",",map {csv_cell($_)} qw(eprintid docid fileid filename main_file security embargo_date document_status file_status local_path_or_expected_directory alternative_generic_path expected_bytes actual_bytes remote_copies archive_root configured_documents_path report_date_utc));
  for my $f (_filtered_files($report,$filter,$ff)) {
    push @lines,join(",",map {csv_cell($_)} ($f->{eprintid},$f->{docid},$f->{fileid},$f->{name},$f->{main},
      $f->{security},$f->{embargo},$f->{doc_status},$f->{state},$f->{path},$f->{alternative},
      $f->{expected},$f->{actual},$f->{remote_copies},$report->{storage}{archive},$report->{storage}{configured},$report->{today}));
  }
  return Encode::encode("UTF-8","\x{FEFF}".join("\r\n",@lines)."\r\n");
}
sub wishes_to_export {
  my ($self)=@_;
  return 0 unless $self->can_be_viewed;
  my $format=$self->{repository}->param("aksara_format")||"";
  return 0 unless $format eq "csv" || $format eq "storagecsv";
  my $report=$self->_report;
  return 0 if $report->{error};
  my $req=$self->{repository}->request;
  my $name=$format eq "storagecsv" ? "aksara-storage-audit.csv" : "aksara-archive.csv";
  EPrints::Apache::AnApache::header_out($req,"Content-Disposition"=>"attachment; filename=$name");
  return 1;
}
sub export_mimetype { return "text/csv; charset=UTF-8"; }
sub export {
  my ($self)=@_;
  return unless $self->can_be_viewed;
  my $r=$self->_report;
  return if $r->{error};
  if (($self->{repository}->param("aksara_format")||"") eq "storagecsv") {
    print storage_csv_bytes($r,$self->_filter,$self->_file_filter);
  } else {
    print csv_bytes($r,$self->_filter);
  }
}
1;
