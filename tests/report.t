use strict;
use warnings;
use utf8;
use Test::More;
use FindBin;
use File::Temp qw(tempdir);
use File::Path qw(make_path);
use lib "$FindBin::Bin/stubs", "$FindBin::Bin/../source/lib/plugins";
use EPrints::Plugin::Screen::Aksara;
my $pkg="EPrints::Plugin::Screen::Aksara";
my $today="2026-12-24";
my @cases=(
 ["public, license",{security=>"public",license=>"cc_by_4",main_ok=>1},"public",undef],
 ["public, no licence",{security=>"public",main_ok=>1},"public","missing_license"],
 ["future embargo",{security=>"validuser",embargo=>"2027-01-01",main_ok=>1},"embargo",undef],
 ["today embargo",{security=>"validuser",embargo=>$today,main_ok=>1},"embargo",undef],
 ["past embargo",{security=>"validuser",embargo=>"2026-12-23",main_ok=>1},"review","expired_embargo"],
 ["misconfigured public embargo",{security=>"public",embargo=>"2027-01-01",main_ok=>1},"embargo","embargo_conflict"],
 ["invalid date",{security=>"public",embargo=>"2026-02-30",main_ok=>1},"review","invalid_embargo"],
 ["partial date",{security=>"staffonly",embargo=>"2026-12",main_ok=>1},"review","invalid_embargo"],
 ["restricted user",{security=>"validuser",main_ok=>1},"restricted",undef],
 ["staff only",{security=>"staffonly",main_ok=>1},"restricted",undef],
 ["missing security",{main_ok=>1},"review","unknown_security"],
 ["unknown security",{security=>"other",main_ok=>1},"review","unknown_security"],
 ["missing main",{security=>"public",main_ok=>0},"review","missing_main"],
);
for (@cases) {
  my ($name,$d,$status,$flag)=@$_;
  my $r=$pkg->can("classify_document")->({storage_ok=>1,%$d},$today);
  is($r->{status},$status,$name);
  ok($r->{flags}{$flag},"flag: $flag") if $flag;
}
{
  package MockItem;
  sub new {my ($class,%v)=@_;bless \%v,$class}
  sub id {$_[0]{id}}
  sub get_value {$_[0]{$_[1]}}
  sub has_relation {$_[0]{volatile}||0}
  sub get_main {$_[0]{main}}
  sub files {%{$_[0]{files}||{}}}
  package MockList;
  sub new {my ($class,$a)=@_;bless {a=>$a},$class}
  sub count {scalar @{$_[0]{a}}}
  sub map {my($self,$f)=@_;$f->(undef,undef,$_) for @{$self->{a}}}
  package MockDataset;
  sub search {MockList->new($_[0]{a})}
  package MockNode;
  sub appendChild {push @{$_[0]{children}},$_[1]}
  package MockRepo;
  sub new {my ($class,%v)=@_;bless \%v,$class}
  sub dataset {bless {a=>$_[0]{sets}{$_[1]}},'MockDataset'}
  sub config {$_[0]{cfg}{$_[1]}}
  sub current_user {$_[0]{user}}
  sub plugin {bless {}, "EPrints::Plugin::Storage::Local"}
  sub param {$_[0]{params}{$_[1]}}
  sub make_doc_fragment {bless {children=>[]},'MockNode'}
  sub make_element {my($self,$tag,%attrs)=@_;bless {tag=>$tag,attrs=>\%attrs,children=>[]},'MockNode'}
  sub make_text {my($self,$text)=@_;bless {text=>$text},'MockNode'}
  sub log { }
}
my @archive=map {MockItem->new(id=>$_, title=>$_==1?'=HYPERLINK("x")':"Judul café $_",date=>"2025-02",type=>"article",dir=>"disk0/00/00/00/0$_")} 1..7;
my @docs=(
 MockItem->new(id=>1,eprintid=>1,security=>"public",license=>"cc_by_4",main=>"a.pdf",files=>{"a.pdf"=>500}),
 MockItem->new(id=>2,eprintid=>1,security=>"public",volatile=>1,main=>"index.txt",files=>{"index.txt"=>100}),
 MockItem->new(id=>3,eprintid=>1,security=>"staffonly",main=>"x.pdf",files=>{"x.pdf"=>500}),
 MockItem->new(id=>4,eprintid=>2,security=>"validuser",date_embargo=>"2027-01-01",main=>"a.pdf",files=>{"a.pdf"=>500}),
 MockItem->new(id=>5,eprintid=>3,security=>"staffonly",main=>"a.pdf",files=>{"a.pdf"=>500}),
 MockItem->new(id=>6,eprintid=>5,security=>"public",main=>"a.pdf",files=>{"a.pdf"=>0}),
 MockItem->new(id=>7,eprintid=>6,security=>"public",volatile=>1),
 MockItem->new(id=>8,eprintid=>7,security=>"public",main=>"a.pdf",files=>{"a.pdf"=>500}),
 MockItem->new(id=>9,eprintid=>99,security=>"public",main=>"a.pdf",files=>{"a.pdf"=>500}),
);
my $root=tempdir(CLEANUP=>1);
for my $d (@docs) {
  $d->{pos}=1;
  my $folder=$d->{eprintid}==99?"disk0/00/00/00/99":"disk0/00/00/00/0".$d->{eprintid};
  # Distinct document positions, including volatile versions.
  $d->{pos}=2 if $d->{id}==2;
  $d->{pos}=3 if $d->{id}==3;
  my $dir="$root/$folder/".sprintf("%02d",$d->{pos});
  make_path($dir);
  my @files;
  for my $name (keys %{$d->{files}||{}}) {
    my $size=$d->{files}{$name};
    open my $fh,">","$dir/$name" or die $!;
    print {$fh} "a" x $size;
    close $fh;
    push @files,MockItem->new(id=>100+$d->{id},filename=>$name,filesize=>$size,
      copies=>[{pluginid=>"Storage::Local",sourceid=>$name}]);
  }
  $d->{files}=\@files;
}
my $repo=MockRepo->new(sets=>{archive=>\@archive,document=>\@docs,inbox=>[MockItem->new(id=>99)],buffer=>[]},cfg=>{aksara_enabled=>1,rel_cgipath=>"/cgi",documents_path=>$root,archiveroot=>"/mock/archive"},user=>MockItem->new(usertype=>"admin"),params=>{});
my $report=$pkg->can("collect_report")->($repo,$today);
is_deeply($report->{status},{public=>2,embargo=>1,restricted=>1,metadata=>2,review=>1},"exclusive deposit counts");
is($report->{total},7,"archive count");
is($report->{inbox},1,"draft count separately");
is($report->{volatile},2,"volatile derivatives excluded");
is($report->{primary},6,"primary document count");
is($report->{public_docs},2,"public document count");
is($report->{licensed_docs},1,"licensed public count");
is($report->{flags}{mixed_access},1,"mixed access flagged");
is($report->{flags}{volatile_only},1,"volatile-only flagged");
is($report->{flags}{missing_license},1,"missing licence flagged");
is($report->{years}{2025}{total},7,"year grouping");
is($report->{types}{article}{public},2,"type grouping");
my $csv=$pkg->can("csv_bytes")->($report,"public");
like($csv,qr/\xEF\xBB\xBF/,"UTF-8 BOM");
like($csv,qr/"'=HYPERLINK\(""x""\)"/,"formula sanitized and quotes escaped");
is(scalar(split /\r\n/,$csv),3,"filtered CSV rows");
my $screen=$pkg->new(repository=>$repo);
ok($screen->can_be_viewed,"admin allowed");
$repo->{user}=MockItem->new(usertype=>"editor");
ok(!$screen->can_be_viewed,"editor blocked");
$repo->{user}=undef;
ok(!$screen->can_be_viewed,"anonymous blocked");
$repo->{user}=MockItem->new(usertype=>"admin");
$repo->{cfg}{aksara_enabled}=0;
ok(!$screen->can_be_viewed,"disabled archive blocked");
$repo->{cfg}{aksara_enabled}=1;
$screen->{aksara_report}=$report;
ok(eval {$screen->render;1},"dashboard renders using simulated DOM");
$repo->{cfg}{aksara_max_records}=1;
ok($pkg->can("collect_report")->($repo,$today)->{error},"oversize blocked without partial statistics");
$repo->{cfg}{aksara_max_records}=20000;
$repo->{sets}{archive}=[];
my $zero=$pkg->can("collect_report")->($repo,$today);
is($zero->{total},0,"empty archive");
is($pkg->can("_pct")->(0,0),"N/A","zero denominator");
$repo->{sets}{archive}=\@archive;
my $st={root=>$root,configured=>$root,archive=>"/mock/archive",local_enabled=>1};
my $fdir="disk0/00/00/00/01/01";
my $check=$pkg->can("check_local_path");
my $audit=$pkg->can("audit_file");
is($report->{file_status}{ready},5,"physical ready files");
is($report->{file_status}{empty},1,"physical empty file");
is($report->{configured_public},3,"configured public separately counted");
is($report->{flags}{storage_not_ready},1,"storage review indicator");
is($check->($st,"$fdir/a.pdf",500)->{state},"ready","real file path and metadata size");
is($check->($st,"$fdir/no.pdf",500)->{state},"missing","missing on disk");
is($check->($st,"$fdir/a.pdf",499)->{state},"size_mismatch","mismatch in actual bytes");
is($check->($st,"$fdir/a.pdf","")-> {state},"size_unknown","unknown expected size");
is($check->($st,"../outside.pdf",10)->{state},"unsafe_path","block traversal");
is($check->($st,"$fdir",500)->{state},"not_regular","directory not accepted as file");
symlink "$root/$fdir/a.pdf","$root/$fdir/link.pdf" or die $!;
is($check->($st,"$fdir/link.pdf",500)->{state},"unsafe_path","symlink blocked");
symlink "$root/$fdir","$root/linked" or die $!;
is($check->($st,"linked/a.pdf",500)->{state},"unsafe_path","symlink directory blocked");
my $remote=MockItem->new(id=>999,filename=>"a.pdf",filesize=>500,copies=>[{pluginid=>"Storage::Remote",sourceid=>"remote"}]);
is($audit->($st,$fdir,$remote)->{state},"remote_unverified","remote storage not fetched");
$remote->{copies}=[];
is($audit->($st,$fdir,$remote)->{state},"unregistered","unregistered local file not counted");
$remote->{copies}=[{pluginid=>"Storage::Local",sourceid=>"a.pdf"}];
is($audit->($st,$fdir,$remote)->{state},"ready","registered local named copy");
open my $bin,">","$root/$fdir/999.bin" or die $!; print {$bin} "b"x500; close $bin;
is($audit->($st,$fdir,$remote)->{path},"$root/$fdir/999.bin","generic file takes precedence");
unlink "$root/$fdir/999.bin";
$remote->{copies}=[{pluginid=>"Storage::Local",sourceid=>"../outside"}];
is($audit->($st,$fdir,$remote)->{state},"unsafe_path","unsafe source ID blocked");
my $scsv=$pkg->can("storage_csv_bytes")->($report,"all","ready");
is(scalar(split /\r\n/,$scsv),6,"filtered physical-file CSV");
like($scsv,qr/\Q$root\E/,"CSV includes actual filesystem path");
my $gone=$docs[7]{files}[0];
unlink "$root/disk0/00/00/00/07/01/a.pdf" or die $!;
my $after=$pkg->can("collect_report")->($repo,$today);
is($after->{status}{public},1,"missing physical file cannot count as ready public");
is($after->{status}{review},2,"missing physical file marked review");
is($after->{file_status}{missing},1,"missing file counted");
is($after->{configured_public},3,"configured access unaffected by missing physical file");
$repo->{cfg}{aksara_max_files}=2;
ok($pkg->can("collect_report")->($repo,$today)->{error},"file limit refuses partial report");
$repo->{cfg}{aksara_max_files}=100;
$repo->{cfg}{documents_path}="$root/missing_storage";
my $unavailable=$pkg->can("collect_report")->($repo,$today);
is($unavailable->{status}{public},0,"unavailable documents root yields no ready public records");
ok($unavailable->{file_status}{storage_unverified},"unavailable storage explicitly flagged");
my $disabled={%$st,local_enabled=>0};
$remote->{copies}=[{pluginid=>"Storage::Local",sourceid=>"a.pdf"}];
is($audit->($disabled,$fdir,$remote)->{state},"storage_unverified","disabled native local backend not verified");
is($report->{configured_deposits},3,"configured-public deposits count distinct deposits");
is($report->{readiness_gap},1,"one configured-public deposit not locally ready");
is($after->{configured_deposits},3,"configured-public deposit count retained after file loss");
is($after->{readiness_gap},2,"readiness gap increases when physical file disappears");
is($zero->{configured_deposits},0,"empty archive configured count zero");
is($zero->{readiness_gap},0,"empty archive gap count zero");
my $deposit_csv=$pkg->can("csv_bytes")->($report,"all");
like($deposit_csv,qr/"configured_public_deposit","readiness_gap_deposit"/,"CSV includes deposit-level readiness gap indicators");

# Regression: exercise the real file-status links generated by render().
my @statuses=qw(ready missing unreadable empty size_mismatch size_unknown not_regular unsafe_path unregistered remote_unverified storage_unverified);
for my $state (@statuses) {
  my $url=eval {$screen->_url(aksara_status=>"all",aksara_files=>$state)};
  is($url,"/cgi/users/home?screen=Aksara&aksara_files=$state&aksara_status=all","URL filter for $state");
}
# Build an actual size mismatch with the existing local fixture.
$repo->{cfg}{documents_path}=$root;
$repo->{cfg}{aksara_max_files}=100;
my $original_size=$docs[0]{files}[0]{filesize};
$docs[0]{files}[0]{filesize}=$original_size+1;
my $mismatch=$pkg->can("collect_report")->($repo,$today);
ok($mismatch->{file_status}{size_mismatch},"real size mismatch present in dataset");
$screen->{aksara_report}=$mismatch;
my $dashboard_ok=eval {$screen->render;1};
diag("Dashboard render exception: $@") unless $dashboard_ok;
ok($dashboard_ok,"dashboard still renders with size_mismatch");
ok(!eval {$screen->_url(aksara_files=>q{x&y});1},"unsafe query rejected");

done_testing();
