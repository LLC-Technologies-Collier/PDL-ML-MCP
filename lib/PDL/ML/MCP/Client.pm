package PDL::ML::MCP::Client;

use 5.016;
use strict;
use warnings;
use Carp qw(croak);
use IO::Handle;
use IPC::Open2 qw(open2);
use HTTP::Tiny;
use JSON::PP qw(encode_json decode_json);

our $VERSION = '0.002';

sub new {
    my ($class, %args) = @_;
    return bless {
        command  => $args{command},   # arrayref for stdio transport
        url      => $args{url},       # string for HTTP transport
        http     => $args{http} // HTTP::Tiny->new(timeout => 30),
        next_id  => 1,
        pid      => undef,
        in_fh    => $args{in_fh},
        out_fh   => $args{out_fh},
    }, $class;
}

sub connect {
    my ($self) = @_;
    return 1 if defined $self->{url} || (defined $self->{in_fh} && defined $self->{out_fh});
    croak 'command arrayref or url required' unless ref($self->{command}) eq 'ARRAY' && @{ $self->{command} };
    my ($chld_out, $chld_in);
    my $pid = open2($chld_out, $chld_in, @{ $self->{command} });
    binmode($chld_out, ':raw');
    binmode($chld_in,  ':raw');
    $chld_in->autoflush(1);
    $self->{pid}    = $pid;
    $self->{in_fh}  = $chld_out;
    $self->{out_fh} = $chld_in;
    return 1;
}

sub rpc {
    my ($self, $method, $params) = @_;
    $self->connect unless defined $self->{url} || (defined $self->{in_fh} && defined $self->{out_fh});
    my $req = {
        jsonrpc => '2.0',
        id      => $self->{next_id}++,
        method  => $method,
        params  => $params // {},
    };
    my $payload = encode_json($req);

    my $resp;
    if (defined $self->{url}) {
        my $res = $self->{http}->post($self->{url}, {
            headers => { 'Content-Type' => 'application/json' },
            content => $payload,
        });
        croak 'MCP HTTP error: ' . $res->{status} unless $res->{success};
        $resp = decode_json($res->{content});
    } else {
        my $out = $self->{out_fh};
        my $in  = $self->{in_fh};
        print {$out} $payload . "\n";
        $out->flush if $out->can('flush');
        my $line = <$in>;
        croak 'MCP stdio EOF' unless defined $line;
        $resp = decode_json($line);
    }

    croak 'MCP RPC error: ' . ($resp->{error}{message} // 'unknown') if $resp->{error};
    croak 'MCP RPC response id mismatch'
        if defined $resp->{id} && $resp->{id} ne $req->{id};
    return $resp->{result};
}

sub initialize { my ($self) = @_; return $self->rpc('initialize', {}); }
sub list_tools { my ($self) = @_; return $self->rpc('tools/list', {})->{tools} // []; }
sub call_tool  { my ($self, $name, $args) = @_; return $self->rpc('tools/call', { name => $name, arguments => $args // {} }); }

sub close {
    my ($self) = @_;
    close $self->{out_fh} if $self->{out_fh};
    close $self->{in_fh}  if $self->{in_fh};
    if ($self->{pid}) {
        waitpid($self->{pid}, 0);
        $self->{pid} = undef;
    }
    return 1;
}

sub DESTROY {
    my ($self) = @_;
    $self->close if $self->{pid};
}

1;

__END__

=head1 NAME

PDL::ML::MCP::Client - Pure-Perl Model Context Protocol (MCP) stdio client for PDL::ML

=head1 SYNOPSIS

    use PDL::ML::MCP::Client;

    my $client = PDL::ML::MCP::Client->new(command => ['perl', 'mcp-server.pl']);
    $client->initialize;
    my $tools  = $client->list_tools;
    my $result = $client->call_tool('add', { a => 2, b => 3 });
    $client->close;

=head1 METHODS

The methods that contact the server die if it returns an error.

=head2 new

=for ref

Make a client for a server program or a URL.

=for usage

    my $client = PDL::ML::MCP::Client->new(command => [ 'perl', 'mcp-server.pl' ]);
    my $client = PDL::ML::MCP::Client->new(url => 'http://localhost:8080/mcp');

C<in_fh> and C<out_fh> take open filehandles to read from and write to, in place
of a command. C<http> takes an object to use in place of L<HTTP::Tiny> with a
30-second timeout.

=head2 connect

=for ref

Start the server program.

=for usage

    $client->connect;

L</rpc> does this when it is needed. It does nothing for a URL or for given
filehandles.

=head2 initialize

=for ref

Start the session and return the server's description.

=for usage

    my $info = $client->initialize;

A hashref with C<protocolVersion>, C<capabilities>, and C<serverInfo>.

=head2 list_tools

=for ref

Return the server's tools as an arrayref.

=for usage

    my $tools = $client->list_tools;

Each is a hashref with C<name>, C<description>, and C<inputSchema>.

=head2 call_tool

=for ref

Run one of the server's tools.

=for usage

    my $result = $client->call_tool('add', { a => 2, b => 3 });
    print $result->{content}[0]{text};

=head2 rpc

=for ref

Call any JSON-RPC method and return its result.

=for usage

    my $result = $client->rpc($method, \%params);

=head2 close

=for ref

Close the connection and wait for the server program to end.

=for usage

    $client->close;

=head1 COPYRIGHT AND LICENSE

Copyright (c) 2026 by Google LLC. Same terms as Perl itself.

=cut
