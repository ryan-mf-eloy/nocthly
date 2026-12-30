import Foundation

/// Words that keep the name filter honest. Everything is folded: lowercase, without accents.
enum WordLists {
    /// Everyday Portuguese and English words, including the ones that are also names ("mark", "clara", "caio").
    /// A misheard name is never one of these, and a name that is one of these needs signs of being called.
    static let ordinary = set("""
        a ai ainda agora ali alta alto alguem algum alguma ano anos ante antes ao aos aqui area as ate atras aula bem boa \
        boas bom bons cada cadeia caiu caio caiam cairam cair caro cara caras carro carros casa casas caso casos causa \
        cena cento certo certa cedo chega chegar cheio cima cinco claro clara claras cliente clientes coisa coisas com \
        como conta contas contra conto corpo cor correr cria criar curto curta da dado dados dai dali dar das data datas \
        de dela dele deles demais dentro depois desde dessa desse desta deste deu dia dias dica dicas dita dito diz dizer do \
        dois dor dos duas ela elas ele eles em era eram ela essa esse esta estado estao estar estava este estou eu exato \
        fala falar falou faz fazer fala fato feita feito fez fica ficar ficou fim final foi fora foram forma forte fui \
        gente geral gera gerar grande grandes grupo ha hoje hora horas ia iam ideia ideias igual ir isso isto ja junto \
        la lado lados lan lar largo le lei leia leao leal leva levar leve lia liam lida lido ligar linha linhas lista livre \
        livro logo longe longo lua lugar luz mais mal mao maos mar mas me medo meia meio melhor menos mes mesa meses mesma \
        mesmo meta metas meu meus mil minha minhas moda modo moral mostra mostrar muda mudar muita muitas muito muitos na \
        nada nao nas nem nesse neste no nome nomes nos nossa nosso nova novas novo novos num numa nunca o obra olha olhar \
        onde ontem os ou outra outras outro outros pai pais para pare parte partes passa passar passo passou pela pelas \
        pelo pelos pena perto pode podem poder pois ponto pontos por porque posso pra pras prazo pro pros prova proxima \
        proximo quais qual quando quanto quantos quase que quem quer quero raio raiz rapido razao real reais rede resto \
        reuniao ria riam rir rio rios risco roda rodar ruim rua ruas sabe saber sai saia sair saiu sala sao se sei seis \
        sem sempre ser seria sera seu seus sim sido so sobre sol sua suas ta tal tao tarde te tela telas tem temos tempo \
        tenho ter teria teste testes teve ti time times tinha tipo tirar toda todas todo todos tom traz tres tu tudo uma \
        umas uns um usa usar usou vai vamos vale valer vao vem ver veria vez vezes vi via vida viram viu voce voces vou \
        voz zero caiam tais lado gravar grava bruta bruto sara saras olha cesar tomas mata matos ramos lima leite prado \
        about after again all also always am an and any anyone are area around as ask at away back bad be been before best \
        better big bit both bring but by call can case change check clean clear close cold come cost could cut date day \
        days deal did do does done door down draw drive during each early easy eight else end even ever every fact fair \
        fall far fast feel few find fine fire first five fix for form found four free friday from full gave general get \
        give go going gone good got great group had half hand hard has have he hear help her here high him his hold home \
        hope hour how idea if in into is issue it its just keep kind knew know land last late launch lead learn leave left \
        less let life like line list little live long look lot low made main make man many may maybe me mean meet meeting \
        men mind mine miss monday month more most move much must my name near need never new next nice night nine no none \
        nor not now of off often old on once one only open or order other our out over own part past pay people place plan \
        point put quite ran rain rather read real red rest review right road room round run said sale same saw say second \
        see seem seen sell send sent set seven she ship short should show side since six small so some soon sort spend \
        start state still stop such sure take talk team tell ten than thank thanks that the their them then there these \
        they thing think this those though three through time to today told tomorrow too took top true try turn two under \
        until up us use used very wait walk want was way we week well went were what when where which while white who whole \
        why wide win with word work world would wrong year yes yet you young your rayon ray ruin roman ribbon lane lean lien \
        mark will grace hope art bill rose jack rob sue pat gene dean dale drew faith joy june april may august summer \
        autumn dawn eve ivy iris violet ruby pearl amber crystal melody harmony brook cliff glen heath clay reed rusty \
        sandy sunny angel chance chase hunter carter cooper mason miles max frank ernest grant lance nick josh pierce skip \
        rich rod sterling victor wade ward wayne bob buck bud jay jimmy mike guy kit penny patience prudence constance \
        christian major king prince justice page price candy cherry daisy holly olive honey destiny trinity royal ace \
        reign storm lee van don ken bin sun song star sky river ocean forest woody norm herb gay dick peg nan tab stew \
        baker taylor parker tanner sawyer tucker archer harper piper skyler blaze ash bay bee dot fern hazel heather ginger \
        rosemary basil robin jade opal coral sage savanna sierra dakota austin brooklyn paris florence chelsea india china \
        rosa vitoria sol linda bela franco marco leo leu paz gloria graca dores socorro conceicao flor margarida jasmim \
        violeta celeste branca branco bento benedito justo inocencio domingos domingo santos natal reis rei estrela perola \
        ambar cristal mel pilar vital modesto prudente clemente constante valente amado querido querida felix feliz julho \
        ceu serena alma aurora ivo tito eva vera rita ciro ramo dora nina marina barbara olivia luzia diamante safira \
        jordao jordana maia maio aline alinha preta preto rico rica pedra lourenco salvador magno augusta augusto nobre \
        api app bug cache carry chrome css data deploy docker figma handle html java jira json kanban key linear macos macro \
        macros marks node notion perl react rust scrum slack sprint sql swift token alive marca marcas baixa barra riscado
        """)

    /// Common given names. Hearing one of them that does not sound like the user's name means somebody else.
    static let givenNames = set("""
        adriana adriano alan alana alessandra alessandro alex alexandre alice alicia aline allan amanda ana anderson andre \
        andrea andreia andrei andressa angela angelica angelo anita antonia antonio ariel arthur artur augusto barbara \
        beatriz benicio bernardo bianca breno brenda bruna bruno caio camila camilo carina carla carlos carolina caroline \
        catarina cauan cecilia celia celio celso cesar cicero clara clarice claudia claudio cleber cristiana cristiane \
        cristiano cristina daiana daiane daniel daniela daniele danilo davi debora denis denise diana diego dirceu diogo \
        douglas edson eduarda eduardo elaine eliana eliane elias elisa elton emanuel emerson emilia emily enzo erica erick \
        erico ester eva evandro everton fabiana fabiano fabio fabiola fabricio felipe fernanda fernando flavia flavio \
        francisca francisco frederico gabriel gabriela geovana geraldo gilberto gilson giovana giovanna giovanni gisele \
        giulia glauco graziela guilherme gustavo heitor helena helio henrique hugo iago iara ian igor ines ingrid irene \
        isabel isabela isabella isadora israel ivan ivana jader janaina jaqueline jean jessica joana joao joaquim joel jonas \
        jorge jose josue joyce juan julia juliana juliane juliano julio junior karen karina karine katia kaua kelly larissa \
        laura leandra leandro leila leonardo leticia lia lidia lilian livia lorena lorenzo luan luana luca lucas lucia \
        luciana luciano lucio luis luisa luiz luiza maira maicon manoel manuela marcela marcelo marcia marcio marco marcos \
        margarete maria mariana mariane marilia marina mario marisa mateus matheus mauricio mauro melissa micaela michel \
        michele miguel milena milton miriam monica murilo nadia natalia nathalia nelson nicolas nicole nilton noemi osmar \
        otavio pablo paloma pamela patricia paula paulo pedro pietra pietro priscila rafael rafaela raiane raissa ramon \
        raquel raul rayane rebeca regina reinaldo renan renata renato ricardo rita roberta roberto robson rodrigo rogerio \
        romulo ronaldo rosana rosangela ruan rubens sabrina samanta samara samuel sandra sandro sara sebastiao sergio \
        sheila silvia silvio simone sofia solange sonia soraia stefany suelen susana tainara tais talita tania tarcisio \
        tatiana tatiane telma teresa thais thales thiago tiago tomas ulisses valdir valeria valter vanessa vera veronica \
        vicente victor victoria vinicius virginia vitor vitoria viviane wagner walter wanderley wellington wesley william \
        willian wilson yago yara yasmin yuri \
        aaron abby abigail adam aidan albert alexander alexis alison alyssa amy andrew andy anna anne anthony ashley audrey \
        austin becky ben benjamin beth blake brad brandon brenda brent brett brian bryan caleb cameron carl carol catherine \
        charles charlie charlotte chloe chris christina christine christopher claire cody cole colin connor corey courtney \
        craig crystal curtis cynthia dana danny darren dave david deborah dennis derek diane donald donna doug dylan ed \
        edward elena eli elijah elizabeth ella ellen emma eric erik erin ethan eugene evan fiona frances fred gary gavin \
        george gina gordon greg gregory hannah harry heather helen henry holly howard ian isaac jackie jackson jacob jake \
        james jamie jan jane janet jared jason jeff jen jenna jennifer jenny jeremy jerry jess jesse jill joan joanna joe \
        john johnny jon jonathan jordan joseph josh joshua judy julian julie justin kaitlyn karl kate katherine kathy katie \
        keith kelsey ken kenneth kevin kim kimberly kristen kristin kyle lauren leah leo leon leslie liam linda lindsay lisa \
        logan lori louis lucy luke lynn madison marc maria marie marilyn marion martha martin mary matt matthew megan mel \
        melanie michael michelle mitchell molly monica nancy natalie nathan neil nicholas noah nora oliver oscar owen pam \
        patrick paul peter phil philip rachel ralph randy raymond rebecca richard rick riley robert roger ron ronald ronan \
        rowan roy russell ruth ryan sally sam samantha sarah scott sean seth shane shannon sharon shawn simon sophia sophie \
        stacy stanley stephanie stephen steve steven stuart susan suzanne tara ted teresa terry theo theodore theresa thomas \
        tim timothy tina todd tom tommy tony tracy travis trevor tyler vanessa vicky vincent wendy will zach zachary zoe
        """)

    private static func set(_ list: String) -> Set<String> {
        Set(list.split(whereSeparator: \.isWhitespace).map(String.init))
    }
}
