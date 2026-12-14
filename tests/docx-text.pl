#!/usr/bin/env perl
# Print the text of a Word document as Word would show it after accepting
# or rejecting every tracked change, one paragraph per line, so tests can
# compare a diff.docx with the renders it came from. Images print as the
# SHA-1 of their contents. Usage: docx-text.pl accept|reject FILE.docx
use strict;
use warnings;
use Digest::SHA qw(sha1_hex);
use Encode qw(decode);
use IO::Uncompress::Unzip qw(unzip $UnzipError);

my ($mode, $file) = @ARGV;
die "usage: docx-text.pl accept|reject FILE.docx\n"
    unless defined $file && $mode =~ /\A(?:accept|reject)\z/;
# The kind of revision that disappears in this mode.
my $removed = $mode eq 'accept' ? 'del' : 'ins';

sub member {
    my ($name) = @_;
    my $data;
    unzip($file => \$data, Name => $name) or return;
    return $data;
}

sub entities {
    my ($text) = @_;
    $text =~ s/&lt;/</g; $text =~ s/&gt;/>/g; $text =~ s/&quot;/"/g;
    $text =~ s/&apos;/'/g; $text =~ s/&#(\d+);/chr($1)/ge; $text =~ s/&amp;/&/g;
    return $text;
}

sub relationships {
    my ($part) = @_;
    my %targets;
    my $xml = member("word/_rels/$part.rels") // return {};
    while ($xml =~ /<Relationship\b([^>]*)>/g) {
        my $attributes = $1;
        my ($id) = $attributes =~ /\bId="([^"]*)"/;
        my ($target) = $attributes =~ /\bTarget="([^"]*)"/;
        $targets{$id} = $target if defined $id && defined $target;
    }
    return \%targets;
}

sub text_of {
    my ($part) = @_;
    my $xml = member("word/$part") // return '';
    $xml = decode('UTF-8', $xml);
    my $rels = relationships($part);
    my @lines;
    # Stacks of open rows and paragraphs; each collects its text.
    my (@rows, $paragraph, $carry);
    my ($in_removed, $in_ppr, $in_trpr, $paragraph_removed, $in_text) = (0, 0, 0, 0, 0);
    my @output = (\@lines);
    while ($xml =~ /\G(?:(<[^>]+>)|([^<]+))/gc) {
        my ($tag, $text) = ($1, $2);
        if (defined $text) {
            $paragraph .= entities($text) if $in_text && !$in_removed && defined $paragraph;
            next;
        }
        if ($tag =~ /\A<w:tr[ >]/) {
            push @rows, { removed => 0, lines => [] };
            push @output, $rows[-1]{lines};
        } elsif ($tag eq '</w:tr>') {
            my $row = pop @rows;
            pop @output;
            push @{$output[-1]}, @{$row->{lines}} unless $row->{removed};
        } elsif ($tag eq '<w:trPr>') {
            $in_trpr = 1;
        } elsif ($tag eq '</w:trPr>') {
            $in_trpr = 0;
        } elsif ($in_trpr && $tag =~ /\A<w:$removed\b.*\/>\z/) {
            $rows[-1]{removed} = 1;
        } elsif ($tag =~ /\A<w:p[ >]/) {
            $paragraph = $carry // '';
            $carry = undef;
            $paragraph_removed = 0;
        } elsif ($tag =~ /\A<w:p\b.*\/>\z/) {
            push @{$output[-1]}, '';
        } elsif ($tag eq '<w:pPr>') {
            $in_ppr = 1;
        } elsif ($tag eq '</w:pPr>') {
            $in_ppr = 0;
        } elsif ($in_ppr && $tag =~ /\A<w:$removed\b.*\/>\z/) {
            $paragraph_removed = 1;
        } elsif ($tag eq '</w:p>') {
            # A removed paragraph mark joins the paragraph to the next one.
            if ($paragraph_removed) {
                $carry = $paragraph;
            } else {
                push @{$output[-1]}, $paragraph;
            }
            $paragraph = undef;
        } elsif ($tag =~ /\A<w:$removed\b[^\/]*>\z/) {
            $in_removed = 1;
        } elsif ($tag eq "</w:$removed>") {
            $in_removed = 0;
        } elsif ($tag =~ /\A<(?:w:t|w:delText|m:t)\b[^\/]*>\z/) {
            $in_text = 1;
        } elsif ($tag =~ /\A<\/(?:w:t|w:delText|m:t)>\z/) {
            $in_text = 0;
        } elsif ($tag =~ /\A<w:(?:br|cr)\b/) {
            # Line breaks and paragraph breaks both separate lines.
            $paragraph .= "\n" if !$in_removed && defined $paragraph;
        } elsif ($tag =~ /\A<w:tab\b.*\/>\z/ && !$in_ppr) {
            $paragraph .= "\t" if !$in_removed && defined $paragraph;
        } elsif ($tag =~ /\A<a:blip\b[^>]*\br:embed="([^"]+)"/) {
            next if $in_removed || !defined $paragraph;
            my $target = $rels->{$1} // die "$file: unknown image relationship $1\n";
            my $image = member("word/$target") // die "$file: missing image $target\n";
            $paragraph .= '[image ' . sha1_hex($image) . ']';
        }
    }
    push @{$output[-1]}, $carry if defined $carry;
    return join("\n", @lines);
}

binmode STDOUT, ':encoding(UTF-8)';
for my $part ('document.xml', 'footnotes.xml') {
    for my $line (split /\n/, text_of($part)) {
        $line =~ s/[ \t\x{a0}]+/ /g;
        $line =~ s/\A | \z//g;
        print "$line\n" if length $line;
    }
}
