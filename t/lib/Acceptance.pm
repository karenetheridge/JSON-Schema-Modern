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
use if "$]" < 5.041010, 'List::Util' => 'any';
use if "$]" >= 5.041010, experimental => 'keyword_any';
use open ':std', ':encoding(UTF-8)'; # force stdin, stdout, stderr into utf8

use Feature::Compat::Try;
use Mojo::File 'path';
use builtin::compat 'blessed';

use if $ENV{AUTHOR_TESTING}, 'Test2::Warnings' => ':fail_on_warning'; # hooks into done_testing unless overridden
use Test::JSON::Schema::Acceptance 1.039;
use Test::Memory::Cycle;
use JSON::Schema::Modern;
use Test2::V0 ();

use constant HAS_UNIFY => Test::JSON::Schema::Acceptance->VERSION >= 1.042;

# supports options:
# - acceptance: options passed to Test::JSON::Schema::Acceptance constructor
# - evaluator: options passed to JSON::Schema::Modern constructor
# - tests: options passed to Test::JSON::Schema::Acceptance::acceptance method
# - output_file: filename to print results to (default: none)
sub acceptance_tests (%options) {
  local $Test::Builder::Level = $Test::Builder::Level + 1;

  my $note = $ENV{AUTHOR_TESTING} || $ENV{AUTOMATED_TESTING} ? \&Test2::V0::diag : \&Test2::V0::note;
  $note->('');
  foreach my $env (qw(AUTHOR_TESTING AUTOMATED_TESTING EXTENDED_TESTING NO_TODO TEST_DIR NO_SHORT_CIRCUIT)) {
    $note->($env.': '.($ENV{$env} // '<undef>'));
  }
  $note->('');

  my $accepter = Test::JSON::Schema::Acceptance->new(
    include_optional => 1,
    verbose => $ENV{AUTOMATED_TESTING},
    test_schemas => $ENV{AUTHOR_TESTING},
    $options{acceptance}->%*,
    $ENV{TEST_DIR} ? (test_dir => $ENV{TEST_DIR})
      : $ENV{TEST_PREFIXDIR} ? (test_dir => path($ENV{TEST_PREFIXDIR}, qw(validation tests))) : (),
    # only needed for legacy test format (for additional_resources)
    supported_specifications => [ qw(draft4 draft6 draft7 draft2019-09 draft2020-12) ],
  );
  $accepter = $accepter->new(%$accepter,
      test_dir => $accepter->test_dir->child($options{acceptance}{test_subdir}))
    if not $ENV{TEST_DIR} and $options{acceptance}{test_subdir};

  $note->('Using JSON decoder: ', blessed($accepter->_json_serializer), ' ', $accepter->_json_serializer->VERSION);
  $note->('');

  my $js = JSON::Schema::Modern->new($options{evaluator}->%*);
  my $js_short_circuit = $ENV{NO_SHORT_CIRCUIT} || JSON::Schema::Modern->new($options{evaluator}->%*, short_circuit => 1);

  # for legacy tests, called by TJSA at the beginning of testing;
  # for unify tests, called by TJSA just before each (some) test(s) run
  my $add_resource = sub ($uri, $schema, %resource_options) {
    if (not HAS_UNIFY) {
      return if $uri =~ m{/draft-next/};
      return if $uri =~ m{/v1/};
    }

    try {
      my $doc = my $document = JSON::Schema::Modern::Document->new(
        schema => $schema,
        evaluator => $js,
        %resource_options,
      );

      $js->remove_resource($uri, { entire_document => 1 });
      $js->add_document($uri => $doc);

      if (not $ENV{NO_SHORT_CIRCUIT}) {
        $js_short_circuit->remove_resource($uri);
        $js_short_circuit->add_document($uri => $doc);
      }
    }
    catch ($e) {
      die blessed($e) && $e->isa('JSON::Schema::Modern::Result') ? $e->dump : $e;
    }
  };

  $accepter->acceptance(
    validate_data => sub ($schema, $instance_data, %options) {
      # passed with unify tests only
      my %evaluate_options = (
          (any { $_ eq 'format-annotation' } ($options{tags}//[])->@*) ? (validate_formats => 0)
        : (any { $_ eq 'format-assertion' } ($options{tags}//[])->@*) ? (validate_formats => 1)
        : ());

      # don't waste time testing formats twice
      my $no_short_circuit = 0+!!($ENV{NO_SHORT_CIRCUIT}
        || grep +(exists $evaluate_options{$_}), qw(format-annotation format-assertion));

      Test2::V0::note('additional evaluator options: ', $::dumper->encode(\%evaluate_options))
        if keys %evaluate_options;

      my $result = $js->evaluate($instance_data, $schema, \%evaluate_options);
      my $result_short = $no_short_circuit
        || $js_short_circuit->evaluate($instance_data, $schema, \%evaluate_options);

      die 'result is not a JSON::Schema::Modern::Result object'
        if not $result->isa('JSON::Schema::Modern::Result');

      Test2::V0::note('result: ', $result->dump) if ref $schema;

      if (not $no_short_circuit) {
        die 'short-circuited result is not a JSON::Schema::Modern::Result object'
          if not $result_short->isa('JSON::Schema::Modern::Result');
        Test2::V0::note('short-circuited result: '. $result_short->dump) if ref $schema;
        die 'results inconsistent between short_circuit = false and true'
          if ($result->valid xor $result_short->valid);
      }

      my $in_todo;

      # if any errors contain an exception, generate a warning so we can be sure
      # to count that as a failure (an exception would be caught and perhaps TODO'd).
      # (This might change if tests are added that are expected to produce exceptions.)
      foreach my $r ($result, ($ENV{NO_SHORT_CIRCUIT} ? () : $result_short)) {
        Test2::V0::diag('evaluation generated an exception: '.$_->dump)
          foreach
            grep +($_->{error} =~ /^EXCEPTION/
                && $_->{error} !~ /(max|min)imum value is not a number\z/)   # optional/bignum.json
                && !($in_todo //= grep $_->{todo}, Test2::API::test2_stack->top->{_pre_filters}->@*),
              $r->errors;
      }

      ($result->valid, $result->TO_JSON);
    },
    add_resource => $add_resource,
    @ARGV ? (tests => { file => \@ARGV }) : (),
    ($options{test} // {})->%*,
  );

  memory_cycle_ok($js, 'no leaks in the main evaluator object');
  memory_cycle_ok($js_short_circuit, 'no leaks in the short-circuiting evaluator object')
    if not $ENV{NO_SHORT_CIRCUIT};

  path('t/results/'.$options{output_file})->spew($accepter->results_text, 'UTF-8')
    if $ENV{AUTHOR_TESTING};
}

1;
