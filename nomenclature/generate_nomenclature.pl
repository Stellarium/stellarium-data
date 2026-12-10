#!/usr/bin/perl
#
# This is tool to extract nomenclature data from the DBF files, which are 
# distributed on the web page https://planetarynames.wr.usgs.gov
#
# Please extract all DBF files from archives into this directory and run the tool.
#
# Copyright (c) 2017, 2018, 2019, 2023 Alexander Wolf
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
#

use strict;
use DBI;
use DBD::XBase;

my @dbfiles;
my $dbf="./dbf/";

opendir(DIR, "$dbf") or die "can't open dir: $dbf";
while(defined(my $file = readdir(DIR))) {
    if ($file =~ /\.dbf$/) { push @dbfiles, $file; }
}

my @header;
#open(TMPL, "<:encoding(UTF-8)", "./header.tmpl");
open(TMPL, "<./header.tmpl");
@header = <TMPL>;
close TMPL;

# Some objects do not have DBF for nomenclature; let's use extra file for it
my @extra;
#open(TMPL, "<:encoding(UTF-8)", "./nomenclature.extra");
open(TMPL, "<./nomenclature.extra");
@extra = <TMPL>;
close TMPL;

#open(FAB, ">:encoding(UTF-8)", "./nomenclature.fab");
open(FAB, ">./nomenclature.fab");
for(my $j=0;$j<scalar(@header);$j++) {
    print FAB $header[$j];
}
print FAB "\n";

# Reading fixes for the truncated origin statements
my @fixdesc;
open(FIXDESC, "<./nomenclature-desc.fix");
@fixdesc = <FIXDESC>;
close FIXDESC;
my %origins = ();
for (my $k=0;$k<scalar(@fixdesc);$k++) {
    my $data = $fixdesc[$k];
    
    if (substr($data, 0, 1) eq '#') { next; } # skip comments
    
    my @column = split("\t", $data);
    my $statement = $column[1];
    $statement =~ s/\r\n//gi;
    $origins{$column[0]} = $statement;
}

# Reading fixes for typos
my @fixtypo;
open(FIXTYPO, "<./nomenclature-typo.fix");
@fixtypo = <FIXTYPO>;
close FIXTYPO;
my %typofixes = ();
for (my $z=0;$z<scalar(@fixtypo);$z++) {
    my $tfix = $fixtypo[$z];
    
    if (substr($tfix, 0, 1) eq '#') { next; } # skip comments
    
    my @fix = split("\t", $tfix);
    my $text = $fix[1];
    $text =~ s/\r\n//gi;
    $typofixes{$fix[0]} = $text;
}

# Reading fixes for data
my @fixdata;
open(FIXDATA, "<./nomenclature-data.fix");
@fixdata = <FIXDATA>;
close FIXDATA;
my %datafixes = ();
for (my $x=0;$x<scalar(@fixdata);$x++) {
    my $dfix = $fixdata[$x];
    
    if (substr($dfix, 0, 1) eq '#') { next; } # skip comments
    
    my @df = split("\t", $dfix);
    my $wt = $df[1];
    my $ct = $df[2];
    chomp $ct;
    my $tpair = $wt."::".$ct;
    $datafixes{$df[0]} = $tpair;
}


open(NOTE, ">./nomenclature.warning");
print NOTE "#\n# WARNING: the truncated origin statements\n#\n";

open(TYPO, ">./nomenclature.typo");
print TYPO "#\n# WARNING: probables typos and mistakes\n#\n";

open(UPTD, ">./nomenclature.updates");
print UPTD "#\n# WARNING: updated data\n#\n";

my @dbfiless = sort @dbfiles;
for(my $i=0; $i<scalar(@dbfiless); $i++)
{
    my $fileName = $dbfiless[$i];
    my $planetName  = $fileName;
    $planetName =~ s/_nomenclature([\w]*).dbf//gi;
    my $pName   = substr($planetName, 0, 1);
    my $pNameLC = substr($planetName, 1);
    $pNameLC = lc $pNameLC;
    $pName .= $pNameLC;

    my $dbh = DBI->connect("DBI:XBase:./") or die $DBI::errstr;
    my $dbname = $dbf.$fileName;
    my $sth = $dbh->prepare("SELECT name, clean_name, diameter, center_lon, center_lat, code, link, type, origin FROM $dbname ORDER BY code ASC") or die $dbh->errstr;
    $sth->execute() or die $sth->errstr;
    
    while(my $arr = $sth->fetchrow_arrayref)
    {
	my $cbname = sprintf("%-12s", $pName);
	my $id = $arr->[6];
	$id =~ s/http\:\/\/planetarynames\.wr\.usgs\.gov\/Feature\///gi;
	my $pfid = sprintf("%5d", $id);
	my $latitude  = sprintf "%.6f", $arr->[4];
	my $longitude = sprintf "%.6f", $arr->[3];
	my @ntype = split(",",$arr->[7]);
	my $type = lc $ntype[0]; # context
	my $featureName = $arr->[0];
	my $origin = $arr->[8];
	$origin =~ s/\r\n/ /gi;
	
	# remove leading spaces
	$featureName =~ s/^\s//gi;

	my $message = $cbname."[".$pfid."] ";
	my $msg = "";
	my $save = "";

	# fixed truncated origin statements
	if(exists($origins{$id}))
	{
		$save = $origin;
		$origin = $origins{$id};
		chomp $origin;
		$msg = $save." -> ".$origin;
	}
	
	# fixes typos
	my $hasTypo = 0;
	while((my $key, my $value) = each %typofixes)
	{
		chomp $value;
		$save = $origin;
		if ($origin =~ s/$key/$value/)
		{
			$hasTypo = 1;
			$msg = $save." -> ".$origin;
		}
	};
	
	#fixes data
	my $hasFix = 0;
	if(exists($datafixes{$id}))
	{
		my @wc = split("::",$datafixes{$id});
		$save = $origin;
		if ($origin =~ s/$wc[0]/$wc[1]/)
		{
			$hasFix = 1;
			$msg = $save." -> ".$origin;
		}
	}

	$message .= $msg."\n";

	# reports
	if (length($origin)>=250)
	{
	    print NOTE $message;
	}
	if ($hasTypo==1)
	{
	    print TYPO $message;
	}
	if ($origin =~ /\w\s\/\w/ || $origin =~ /\s{2,}/ || $origin =~ /\s\,/ || $origin =~ /\s\./ || $origin =~ /\s\;/)
	{
	    $save = $origin;
	    $origin =~ s/\w\s/\w/g;
	    $origin =~ s/\s{2,}/ /g;
	    $origin =~ s/\s\,/\,/g;
	    $origin =~ s/\s\./\./g;
	    $origin =~ s/\s\;/\;/g;
	    chomp $message;
	    print TYPO $message.$save." -> ".$origin."\n";
	}
	if ($hasFix==1)
	{
	    print UPTD $message;
	}
	# if ($featureName !~ m/\'/ && $featureName !~ m/\./) { $featureName = $arr->[1]; }
	print FAB "# TRANSLATORS: (".$pName."); ".$origin."\n";
	$origin =~ s/ \"/ “/g;
	$origin =~ s/\"/”/g;
	print FAB $pName."\t".$id."\t_(\"".$featureName."\",\"".$type."\")\t".$arr->[5]."\t".$latitude."\t".$longitude."\t".$arr->[2]."\t_(\"".$origin."\",\"origin\")\n";
    }
}

close NOTE;
close TYPO;
close UPTD;

for(my $k=0;$k<scalar(@extra);$k++) {
    print FAB $extra[$k];
}
print FAB "\n";

close FAB;

