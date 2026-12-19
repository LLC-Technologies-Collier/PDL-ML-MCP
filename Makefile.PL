use strict;
use warnings;
use ExtUtils::MakeMaker;

WriteMakefile(
    NAME             => 'PDL::ML::MCP::Server',
    DISTNAME         => 'PDL-ML-MCP',
    VERSION_FROM     => 'lib/PDL/ML/MCP/Server.pm',
    ABSTRACT_FROM    => 'lib/PDL/ML/MCP/Server.pm',
    AUTHOR           => 'C.J. Collier <cjac@google.com>',
    LICENSE          => 'perl_5',
    MIN_PERL_VERSION => '5.016',
    PREREQ_PM        => {
        'JSON::PP' => '0',
    },
    META_MERGE => {
        'meta-spec' => { version => 2 },
        resources   => {
            repository => {
                type => 'git',
                url  => 'https://github.com/PDLPorters/PDL-ML-MCP.git',
                web  => 'https://github.com/PDLPorters/PDL-ML-MCP',
            },
            bugtracker => {
                web => 'https://github.com/PDLPorters/PDL-ML-MCP/issues',
            },
        },
    },
);
