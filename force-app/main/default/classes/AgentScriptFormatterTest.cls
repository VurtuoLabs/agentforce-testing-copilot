@IsTest
private class AgentScriptFormatterTest {

    @IsTest
    static void testFormatBlankReturnsEmpty() {
        System.assertEquals('', AgentScriptFormatter.format(''));
        System.assertEquals('', AgentScriptFormatter.format(null));
        System.assertEquals('', AgentScriptFormatter.format('   '));
    }

    @IsTest
    static void testNormalizeLineEndings() {
        String input = 'config:\r\n  name: "test"\r\n  value: 1';
        String result = AgentScriptFormatter.format(input);
        System.assert(result.contains('\n'), 'Should use \\n');
        System.assert(!result.contains('\r'), 'Should not contain \\r');
    }

    @IsTest
    static void testNormalizeIndentation() {
        String input = 'config:\n   developer_name: "HelloWorld"\n     agent_label: "Hello"';
        String result = AgentScriptFormatter.format(input);
        System.assert(result.contains('  developer_name:'), 'Should use 2-space indent');
        System.assert(result.contains('  agent_label:'), 'Should normalize 3 and 5 spaces to 2 and 4');
    }

    @IsTest
    static void testTabsConvertedToSpaces() {
        String input = 'config:\n\tdeveloper_name: "Test"';
        String result = AgentScriptFormatter.format(input);
        System.assert(result.contains('  developer_name:'), 'Tab should become 2 spaces');
        System.assert(!result.contains('\t'), 'Should not contain tabs');
    }

    @IsTest
    static void testTrailingWhitespaceRemoved() {
        String input = 'config:  \n  name: "x"   ';
        String result = AgentScriptFormatter.format(input);
        System.assert(!result.endsWith(' '), 'Trailing whitespace should be removed');
    }

    @IsTest
    static void testFullAgentScript() {
        String input = '# Config block\nconfig:\n  developer_name: "HelloWorld"\n  agent_label: "Hello World"\nsystem:\n  messages:\n    welcome: "Hi!"';
        String result = AgentScriptFormatter.format(input);
        System.assert(result.contains('config:'), 'Should preserve structure');
        System.assert(result.contains('  developer_name:'), 'Should use 2-space indent');
        System.assert(result.contains('  messages:'), 'Should preserve nesting');
        System.assert(result.contains('    welcome:'), 'Should use 4-space indent for nested');
    }
}
