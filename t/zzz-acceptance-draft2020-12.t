# vim: set ft=perl ts=8 sts=2 sw=2 tw=100 et :
use strictures 2;
use 5.020;
use stable 0.031 'postderef';
use experimental 'signatures';
no autovivification warn => qw(fetch store exists delete);
use if "$]" >= 5.022, experimental => 're_strict';
no if "$]" >= 5.031009, feature => 'indirect';
no if "$]" >= 5.033001, feature => 'multidimensional';
no if "$]" >= 5.033006, feature => 'bareword_filehandles';
no if "$]" >= 5.041009, feature => 'smartmatch';
no feature 'switch';
use open ':std', ':encoding(UTF-8)'; # force stdin, stdout, stderr into utf8

use List::Util 1.50 'head';
use Config;
use lib 't/lib';
use Helper;
use Acceptance;
use Test::Needs;

BEGIN {
  my @variables = qw(AUTHOR_TESTING AUTOMATED_TESTING EXTENDED_TESTING);

  plan skip_all => 'These tests may fail if the test suite continues to evolve! They should only be run with '
      .join(', ', map $_.'=1', head(-1, @variables)).' or '.$variables[-1].'=1'
    if not grep $ENV{$_}, @variables;
}

if ($ENV{EXTENDED_TESTING}) {
  test_needs {
    'Email::Address::XS' => '1.04',
    'Data::Validate::Domain' => 0.13,
    'Net::IDN::Encode' => '2.600',
    'Data::Validate::URI' => 0,
  };
}

if ($ENV{AUTHOR_TESTING}) {
  eval { require Email::Address::XS; Email::Address::XS->VERSION(1.04); 1 } or fail $@;
  eval { require Data::Validate::Domain; Data::Validate::Domain->VERSION(0.13); 1 } or fail $@;
  eval { require Net::IDN::Encode; Net::IDN::Encode->VERSION('2.600'); 1 } or fail $@;
  eval { require Data::Validate::URI; 1 } or fail $@;
}

my $version = 'draft2020-12';

my $orig_warn_handler = $SIG{__WARN__};
$SIG{__WARN__} = sub {
  return if $_[0] =~ /^no-longer-supported "dependencies" keyword present \(at location ""\): this should be rewritten as "dependentSchemas" or "dependentRequired"/;
  goto &$orig_warn_handler if $orig_warn_handler;
};

acceptance_tests(
  acceptance => {
    specification => $version,
    HAS_UNIFY ? () : (skip_dir => 'optional/format'),
  },
  evaluator => {
    specification_version => $version,
    collect_annotations => 0,
  },
  output_file => $version.'-acceptance.txt',
  test => {
    skip_tests => [
      # non-spec-compliant behaviour that should not be supported
      { file => [
          'optional/dependencies-compatibility.json',
          HAS_UNIFY ? 'optional/non-schemas.json' : 'optional/refOfUnknownKeyword.json',
        ]},
    ],
    $ENV{NO_TODO} ? () : (todo_tests => [
      # various edge cases that are difficult to accomodate
      $Config{ivsize} < 8 ? { file => 'multipleOf.json', group_description => 'small multiple of large integer', test_description => 'any integer is a multiple of 1e-8' } : (),
      # in Perl, ascii \s only matches [\f\n\r\t] and vertical tab
      { file => 'optional/ecmascript-regex.json', group_description => 'ECMA 262 \s matches whitespace', test_description => [
        'latin-1 non-breaking-space matches',
        'zero-width whitespace matches',
        'paragraph separator matches (line terminator)',
        'EM SPACE matches (Space_Separator)',
      ] },
      { file => 'optional/ecmascript-regex.json', group_description => 'ECMA 262 \S matches everything but whitespace', test_description => [
        'latin-1 non-breaking-space does not match',
        'zero-width whitespace does not match',
        'paragraph separator does not match (line terminator)',
        'EM SPACE does not match (Space_Separator)',
      ] },

      HAS_UNIFY ? (map +{ %$_, file => (
          ref $_->{file} eq 'ARRAY' ? [ map +('format-'.$_.'.json'), $_->{file}->@* ]
        : 'format-'.$_->{file}.'.json') },
      { file => [
          'iri-reference',                       # most strings are considered valid
          'uri-template',                        # not yet implemented
          # these all depend on optional prereqs
          !$ENV{AUTHOR_TESTING} && !eval { require Email::Address::XS; Email::Address::XS->VERSION(1.04); 1 } ? qw(email idn-email) : (),
          !$ENV{AUTHOR_TESTING} && !eval { require Data::Validate::Domain; Data::Validate::Domain->VERSION(0.13); 1 } ? qw(hostname idn-hostname) : (),
          !$ENV{AUTHOR_TESTING} && !eval { require Net::IDN::Encode; Net::IDN::Encode->VERSION('2.600'); 1 } ? 'idn-hostname' : (),
          !$ENV{AUTHOR_TESTING} && !eval { require Data::Validate::URI; 1 } ? 'uri' : (),
        ] },
      # various edge cases that are difficult to accomodate
      { file => 'email', test_description => [ 'an invalid domain', 'an invalid IPv4-address-literal' ] },
      { file => 'hostname', group_description => 'validation of host names', test_description => [ 'trailing dot', 'contains "--" in the 3rd and 4th position' ] },
      { file => 'hostname', group_description => 'validation of A-label (punycode) host names' },
      { file => 'iri', test_description => [
          'an invalid IRI based on IPv6',
          'an IPv6 address without enclosing brackets is invalid',
          'an IPv6 host whose embedded IPv4 has a leading zero is invalid',
          'a trailing newline after a valid IRI is invalid',
          'non-ASCII character in scheme is invalid',
          'scheme starting with a digit is invalid',
          'invalid character in scheme',
          'non-numeric port is invalid',
          'more than one at-sign in the authority is invalid',
          'square brackets are not allowed in a path segment',
        ] },
      { file => 'idn-hostname',
        # IDN decoder, Data::Validate::Domain both have issues
        group_description => [ 'validation of internationalized host names', 'validation of separators in internationalized host names' ] },
      { file => 'uri', test_description => [
          'lone percent sign is invalid',
          'non-numeric port is invalid',
          'leading zero in an embedded IPv4 address is invalid',
          'an IPv6 address without enclosing brackets is invalid',
        ] },
      { file => 'uri-reference', test_description => [
          'an incomplete percent-encoding',
          'a non-numeric port in a network-path reference',
          'a leading zero in the IPv4 part of an IPv6 literal',
          'a colon in the first segment of a relative-path reference',
        ] },
      # note this test was added in TJSA 1.027
      { file => 'ecmascript-regex', group_description => '\a is not an ECMA 262 control escape', test_description => 'when used as a pattern' },
      { file => 'ecmascript-regex', group_description => [
          'Python-specific regular expression syntax is not valid ECMA 262',
          'global inline flag groups are not valid ECMA 262',
        ] },
      { file => 'ecmascript-regex', group_description => 'ECMA 262 lookbehind is valid, including variable width', test_description => 'a variable-width lookbehind (ES2018)' },
      { file => 'ecmascript-regex', group_description => 'ECMA 262 character classes and escapes',
        test_description => [ 'an empty character class is valid ECMA 262', 'a negated empty character class is valid ECMA 262' ] },
      { file => 'email', test_description => [
          'a trailing line feed is not valid',
          'a trailing carriage return is not valid',
          'a trailing space is not valid',
          'a leading space is not valid',
          'a domain label starting with a hyphen is not valid',
          'a domain label ending with a hyphen is not valid',
          'a domain ending with a dot is not valid',
          'empty brackets after the @ are not valid',
          'an IPv4-address-literal with three octets is not valid',
          'an IPv4-address-literal with five octets is not valid',
          'bracketed content that is not an address is not valid',
          'a parenthesis in an unquoted local part is not valid',
          'a parenthesis in the domain is not valid',
          'an invalid domain',
          'an invalid IPv4-address-literal',
        ] },
      { file => 'idn-email', test_description => [
          'a domain label starting with a hyphen is not valid',
          'a domain label ending with a hyphen is not valid',
          'a domain ending with a dot is not valid',
        ] },
      ) : (), # end of unify-specific test exemptions

      { file => 'optional/format-regex.json', group_description => [
          '\a is not an ECMA 262 control escape',
          'Python-specific regular expression syntax is not valid ECMA 262',
          'global inline flag groups are not valid ECMA 262',
          'ECMA 262 lookbehind is valid, including variable width', # "Lookbehind longer than 255 not implemented"
          'ECMA 262 character classes and escapes',
        ] },
    ]),
  },
);

END {
diag <<DIAG

###############################

Attention CPANTesters: you do not need to file a ticket when this test fails. I will receive the test reports and act on it soon. thank you!

###############################
DIAG
  if not is_passing;
}

done_testing;
__END__
see t/results/draft2020-12-acceptance.txt for test results
