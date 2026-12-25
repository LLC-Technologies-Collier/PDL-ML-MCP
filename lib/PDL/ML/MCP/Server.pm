package PDL::ML::MCP::Server;

use 5.016;
use strict;
use warnings;
use Carp qw(croak);
use IO::Handle;
use JSON::PP qw(encode_json decode_json);

our $VERSION = '0.002';

sub new {
    my ($class, %args) = @_;
    return bless {
        name    => $args{name}    // 'pdl-ml-mcp',
        version => $args{version} // $VERSION,
        tools   => {},
    }, $class;
}

sub register_tool {
    my ($self, %spec) = @_;
    my $name = $spec{name} or croak 'tool name required';
    my $cb   = $spec{cb}   or croak 'tool cb coderef required';
    $self->{tools}{$name} = {
        name        => $name,
        description => $spec{description} // '',
        inputSchema => $spec{input_schema} // { type => 'object', properties => {} },
        cb          => $cb,
    };
    return $self;
}

sub handle_message {
    my ($self, $msg) = @_;
    $msg = decode_json($msg) unless ref($msg) eq 'HASH';
    my $is_notification = !exists $msg->{id};
    my $id              = $msg->{id};
    my $method          = $msg->{method} // '';
    my $params          = $msg->{params} // {};

    # JSON-RPC 2.0 notifications (e.g. notifications/initialized) must not receive a response
    return undef if $is_notification;

    if ($method eq 'initialize') {
        return {
            jsonrpc => '2.0',
            id      => $id,
            result  => {
                protocolVersion => '2024-11-05',
                capabilities    => { tools => {} },
                serverInfo      => { name => $self->{name}, version => $self->{version} },
            },
        };
    }

    if ($method eq 'tools/list') {
        my @list = map {
            my $t = $self->{tools}{$_};
            {
                name        => $t->{name},
                description => $t->{description},
                inputSchema => $t->{inputSchema},
            };
        } sort keys %{ $self->{tools} };
        return {
            jsonrpc => '2.0',
            id      => $id,
            result  => { tools => \@list },
        };
    }

    if ($method eq 'tools/call') {
        my $name = $params->{name} // '';
        my $tool = $self->{tools}{$name};
        if (!$tool) {
            return {
                jsonrpc => '2.0',
                id      => $id,
                error   => { code => -32602, message => "Unknown tool '$name'" },
            };
        }
        my ($out, $err);
        {
            local $@;
            $out = eval { $tool->{cb}->($params->{arguments} // {}) };
            $err = $@;
        }
        if ($err) {
            return {
                jsonrpc => '2.0',
                id      => $id,
                error   => { code => -32000, message => '' . $err },
            };
        }
        my $text = ref($out) ? encode_json($out) : ($out // '');
        return {
            jsonrpc => '2.0',
            id      => $id,
            result  => { content => [ { type => 'text', text => $text } ] },
        };
    }

    return {
        jsonrpc => '2.0',
        id      => $id,
        error   => { code => -32601, message => "Method not found: $method" },
    };
}

sub run_stdio {
    my ($self, $in_fh, $out_fh) = @_;
    $in_fh  //= \*STDIN;
    $out_fh //= \*STDOUT;
    $out_fh->autoflush(1);
    while (my $line = <$in_fh>) {
        next unless $line =~ /\S/;
        my ($resp, $err);
        {
            local $@;
            $resp = eval { $self->handle_message($line) };
            $err  = $@;
        }
        if ($err) {
            $resp = { jsonrpc => '2.0', id => undef, error => { code => -32700, message => '' . $err } };
        }
        print {$out_fh} encode_json($resp) . "\n" if defined $resp;
    }
    return 1;
}

1;

__END__

=head1 NAME

PDL::ML::MCP::Server - Pure-Perl Model Context Protocol (MCP) stdio server for PDL::ML

=head1 SYNOPSIS

    use PDL::ML::MCP::Server;

    my $srv = PDL::ML::MCP::Server->new(name => 'pdl-ml-mcp', version => '0.001');
    $srv->register_tool(
        name         => 'add',
        description  => 'Add two numbers',
        input_schema => { type => 'object', properties => { a => { type => 'number' }, b => { type => 'number' } } },
        cb           => sub { my ($args) = @_; return $args->{a} + $args->{b}; },
    );
    $srv->run_stdio;  # reads JSON-RPC 2.0 lines from STDIN, writes to STDOUT

=head1 METHODS

=head2 new

=for ref

Make a server without tools.

=for usage

    my $server = PDL::ML::MCP::Server->new(name => 'my-tools', version => '1.0');

=head2 register_tool

=for ref

Add a tool, or replace the one with the same name.

=for usage

    $server->register_tool(
        name         => 'add',
        description  => 'Add two numbers',
        input_schema => { type => 'object', properties => \%properties },
        cb           => sub { my ($args) = @_; return $args->{a} + $args->{b} },
    );

C<name> and C<cb> are required. C<input_schema> is a JSON Schema, which is sent to
the client but not checked. The coderef returns text, or a reference to be sent as
JSON. If it dies, the client gets the message as an error. Returns the object.

=head2 handle_message

=for ref

Handle one JSON-RPC message and return the response.

=for usage

    my $response = $server->handle_message($json_or_hashref);

Takes JSON text or a hashref, and returns a hashref, or C<undef> for a message
that needs no answer. The methods are C<initialize>, C<tools/list>, and
C<tools/call>.

=head2 run_stdio

=for ref

Answer messages from standard input until it ends.

=for usage

    $server->run_stdio;
    $server->run_stdio($in_fh, $out_fh);

Reads and writes one JSON message per line.

=head1 COPYRIGHT AND LICENSE

Copyright (c) 2026 by Google LLC. Same terms as Perl itself.

=cut
