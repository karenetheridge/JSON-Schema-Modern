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

  test_needs({ 'Test::JSON::Schema::Acceptance' => '1.036' });  # bad remotes
}

if ($ENV{EXTENDED_TESTING}) {
  test_needs {
    'Email::Address::XS' => '1.04',
    'Data::Validate::Domain' => 0.13,
    'Data::Validate::URI' => 0,
  };
}

if ($ENV{AUTHOR_TESTING}) {
  eval { require Email::Address::XS; Email::Address::XS->VERSION(1.04); 1 } or fail $@;
  eval { require Data::Validate::Domain; Data::Validate::Domain->VERSION(0.13); 1 } or fail $@;
  eval { require Data::Validate::URI; 1 } or fail $@;
}

my $version = 'draft6';

my $orig_warn_handler = $SIG{__WARN__};
$SIG{__WARN__} = sub {
  return if $_[0] =~ /^no-longer-supported "id" keyword present \(at location "[^"]+"\): this should be rewritten as "\$id"/;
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
          HAS_UNIFY ? 'optional/non-schemas.json' : (),
        ]},
    ],
    $ENV{NO_TODO} ? () : (todo_tests => [
      # various edge cases that are difficult to accomodate
      $Config{ivsize} < 8 ? { file => 'multipleOf.json', group_description => 'small multiple of large integer', test_description => 'any integer is a multiple of 1e-8' } : (),
      # ascii \s only matches [\f\n\r\t] and vertical tab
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
          'uri-template',                        # not yet implemented
          # these all depend on optional prereqs
          !$ENV{AUTHOR_TESTING} && !eval { require Email::Address::XS; Email::Address::XS->VERSION(1.04); 1 } ? 'email' : (),
          !$ENV{AUTHOR_TESTING} && !eval { require Data::Validate::Domain; Data::Validate::Domain->VERSION(0.13); 1 } ? 'hostname' : (),
          !$ENV{AUTHOR_TESTING} && !eval { require Data::Validate::URI; 1 } ? 'uri' : (),
        ] },
      # various edge cases that are difficult to accomodate
      { file => 'hostname', group_description => 'validation of host names', test_description => 'trailing dot' },
      { file => 'hostname', group_description => 'validation of A-label (punycode) host names' },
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
      ) : (), # end of unify-specific test exemptions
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
see t/results/draft6-acceptance.txt for test results
